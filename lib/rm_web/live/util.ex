defmodule RMWeb.Live.Util do
  use RMWeb, :html
  import Ecto.Query
  import Phoenix.Component
  import RMWeb.CoreComponents, only: [url_for: 1]

  alias Phoenix.Component
  alias Phoenix.LiveView
  alias Phoenix.LiveView.JS
  alias Phoenix.LiveView.Socket
  alias RM.Account
  alias RM.Account.Event
  alias RM.FIRST
  alias RM.Local

  @doc """
  Wrap the socket in a `{:cont, socket}` tuple

  This function is purely cosmetic, allowing most LiveView on_mount callbacks to be completed with
  a pipeline:

      socket
      |> assign(...)
      |> cont()

  """
  @spec cont(Socket.t()) :: {:cont, Socket.t()}
  def cont(socket), do: {:cont, socket}

  @doc """
  Copy data to the browser's clipboard

  This function allows an action (such as `phx-click`) to initiate copying data to the clipboard.
  The data can be simple text or rich data depending on the attributes of the element triggering
  the event.

  ```heex
  <span id="some-element"><%= @id %></span>
  <button phx-click={copy("#some-element")}>Copy ID</button>
  ```

  ## Data Sources

  The data to be copied will be retrieved from the `target` passed. In particular, it will come
  from the following sources, in order of priority:

  * `data-copy` attribute
  * `value`, if the element is an input element
  * Element's inner text

  By default, the data will be copied as plain text. A `data-copy-type` attribute can be added on
  the same element to modify the type of the data. Note that browser support for non-text
  clipboard data is limited.

  ## Integration

  Use of this utility requires the following event listener on the client (usually included in
  `app.js` after the setup of the live socket):

  ```javascript
  window.addEventListener("phx:copy", (event) => {
    let content;
    let copyAttribute = event.target.getAttribute("data-copy");
    let contentType = event.target.getAttribute("data-copy-type");

    if (copyAttribute != null) {
      content = copyAttribute;
    } else if (event.target instanceof HTMLInputElement) {
      content = event.target.value
    } else {
      content = event.target.innerText;
    }

    if (contentType != null) {
      const blob = new Blob([content], { contentType });
      const data = [new ClipboardItem({ [contentType]: blob })];

      navigator.clipboard.write(data)
    } else {
      navigator.clipboard.writeText(content)
    }
  })
  ```
  """
  @spec copy(%JS{}, String.t()) :: %JS{}
  def copy(js \\ %JS{}, target) do
    JS.dispatch(js, "phx:copy", to: target)
  end

  @doc """
  Wrap the socket in a `{:halt, socket}` tuple

  This function is purely cosmetic, allowing most LiveView on_mount callbacks to be completed with
  a pipeline:

      socket
      |> assign(...)
      |> halt()

  """
  @spec halt(Socket.t()) :: {:halt, Socket.t()}
  def halt(socket), do: {:halt, socket}

  @doc """
  Send a `Phoenix.LiveView.JS.exec/1` call to the client

  This function allows `Phoenix.LiveView.JS` functions to be run from the server. Setup requires
  the JS function to be predefined as a `data-*` attribute on an HTML element with a name that
  matches the call:

  ```heex
  <div data-hide={JS.remove_class("opacity-100")} id="target-id" />
  ```

  With this data attribute, the server can call the JS command with:

      push_js(socket, "#target-id", "data-hide")

  The `target` can be any selector accepted by `querySelectorAll` on the client. The command will
  be dispatched to all matching elements.

  ## Integration

  Use of this utility requires the following event listener on the client (usually included in
  `app.js` after the setup of the live socket):

  ```javascript
  window.addEventListener("phx:js-exec", ({ detail: {to, attr} }) => {
    document.querySelectorAll(to).forEach(el => {
      liveSocket.execJS(el, el.getAttribute(attr))
    })
  })
  ```
  """
  @spec push_js(Socket.t(), String.t(), String.t()) :: Socket.t()
  def push_js(socket, target, command) do
    LiveView.push_event(socket, "js-exec", %{attr: command, to: target})
  end

  @doc """
  Merge the given params into the query params present on the socket's URI

  This function helps views ensure the URI state matches the state of the page. It is advisable
  to tie vital page state bidirectionally to the URI state in order to make deep links possible.

  Params with a value of `""`, `false`, or `nil` will be removed entirely.

  ## Setup

  In order for this helper to know the current state of the URI, the view must provide an assign
  `lvu_uri` with a parsed `%URI{}` of the current location. This integration can be set up
  automatically by calling:

      on_mount {#{inspect(__MODULE__)}, :setup_uri}

  Or by using this module (this will set up all of the hooks defined by this module):

      use #{inspect(__MODULE__)}

  """
  @spec push_query(Socket.t(), keyword | map) :: Socket.t()
  def push_query(socket, new_params) do
    current_params = URI.decode_query(socket.assigns.lvu_uri.query || "")
    new_params = for {key, value} <- new_params, into: %{}, do: {to_string(key), value}

    query =
      Map.merge(current_params, new_params)
      |> Enum.reject(fn {_key, value} -> value in ["", false, nil] end)
      |> URI.encode_query()

    suffix = if query != "", do: "?" <> query, else: ""
    LiveView.push_patch(socket, to: socket.assigns.lvu_uri.path <> suffix)
  end

  @doc """
  Wrap the socket in a `{:noreply, socket}` tuple

  This function is purely cosmetic, allowing most LiveView callbacks to be completed with a
  pipeline:

      socket
      |> do_work()
      |> noreply()

  """
  @spec noreply(Socket.t()) :: {:noreply, Socket.t()}
  def noreply(socket), do: {:noreply, socket}

  @doc """
  Wrap the socket in a `{:ok, socket}` tuple

  This function is purely cosmetic, allowing most LiveView mount callbacks to be completed with a
  pipeline:

      socket
      |> assign(...)
      |> ok()

  """
  @spec ok(Socket.t()) :: {:ok, Socket.t()}
  def ok(socket), do: {:ok, socket}

  @doc """
  Refresh the current user
  """
  @spec refresh_user(Socket.t()) :: Socket.t()
  def refresh_user(socket) do
    case socket.assigns[:current_user] do
      %{id: user_id} ->
        assign(socket, current_user: get_user(user_id))

      nil ->
        socket
    end
  end

  @spec get_user(Ecto.UUID.t()) :: Account.User.t()
  defp get_user(user_id) do
    event_assignments =
      from(assignment in Event,
        join: proposal in assoc(assignment, :proposal),
        join: region in assoc(proposal, :region),
        where: proposal.season == region.current_season
      )

    Account.get_user_by_id!(user_id, preload: [:admin, :profile])
    |> RM.Repo.preload([
      :emails,
      :regions,
      event_assignments: event_assignments,
      leagues: [:region],
      teams: [:league, :region]
    ])
    |> Map.update!(:emails, &sort_emails/1)
    |> Map.update!(:leagues, &sort_leagues/1)
    |> Map.update!(:regions, &sort_regions/1)
    |> Map.update!(:teams, &sort_and_filter_teams/1)
  end

  @spec sort_emails([Identity.Schema.Email.t()]) :: [Identity.Schema.Email.t()]
  defp sort_emails(emails) do
    Enum.sort_by(emails, & &1, fn
      %{confirmed_at: %DateTime{}}, %{confirmed_at: nil} -> true
      %{confirmed_at: nil}, %{confirmed_at: %DateTime{}} -> false
      %{email: email_one}, %{email: email_two} -> email_one <= email_two
    end)
  end

  @spec sort_leagues([RM.FIRST.League.t()]) :: [RM.FIRST.League.t()]
  defp sort_leagues(leagues) do
    Enum.sort_by(leagues, & &1.name)
  end

  @spec sort_regions([RM.FIRST.Region.t()]) :: [RM.FIRST.Region.t()]
  defp sort_regions(regions) do
    Enum.sort_by(regions, & &1.name)
  end

  @spec sort_and_filter_teams([RM.Local.Team.t()]) :: [RM.Local.Team.t()]
  defp sort_and_filter_teams(teams) do
    teams
    |> Enum.filter(&(&1.region.current_season == &1.season))
    |> Enum.sort_by(& &1.number)
  end

  @doc """
  Requires that the current user can perform the given `action` on (optional) `data`, and otherwise
  returns a socket with flash error
  """
  @spec require_noreply(LiveView.Socket.t(), atom) :: :ok | LiveView.Socket.t()
  @spec require_noreply(LiveView.Socket.t(), atom, term) :: :ok | LiveView.Socket.t()
  def require_noreply(socket, action, data \\ nil) do
    user = socket.assigns[:current_user]

    if RM.Account.Auth.can?(user, action, data) do
      :ok
    else
      socket
      |> LiveView.put_flash(:error, "You are not authorized to perform this action")
      |> noreply()
    end
  end

  #
  # Hooks
  #

  @doc false
  defmacro __using__(_opt) do
    quote do
      LiveView.on_mount({RMWeb.Live.Util, :setup_season})
      LiveView.on_mount({RMWeb.Live.Util, :setup_timezone})
      LiveView.on_mount({RMWeb.Live.Util, :setup_uri})
    end
  end

  @doc false
  @spec on_mount(term, map, map, Socket.t()) ::
          {:cont, Socket.t()} | {:halt, Socket.t()}
  def on_mount(name, params, session, socket)

  # Fetch FIRST and local league records for the given league code
  #
  # Halts if the league is not found within the given region and season.
  #
  def on_mount(:check_league, %{"league" => league_code}, _session, socket) do
    season = socket.assigns[:season]
    region = socket.assigns[:region]

    first_league = FIRST.get_league_by_code(region, league_code, season: season)
    local_league = Local.get_league_by_code(region, league_code, preload: [:settings])

    if is_nil(first_league) and is_nil(local_league) do
      socket
      |> LiveView.put_flash(:error, "League not found")
      |> LiveView.redirect(to: url_for([season, region]))
      |> halt()
    else
      socket
      |> assign(first_league: first_league, local_league: local_league)
      |> cont()
    end
  end

  def on_mount(:check_league, _params, _session, socket) do
    socket
    |> assign(first_league: nil, local_league: nil)
    |> cont()
  end

  # Fetch the FIRST region record for the given region abbreviation
  #
  # Halts if the region is not found.
  #
  def on_mount(:check_region, %{"region" => region_abbr}, _session, socket) do
    case FIRST.fetch_region_by_abbreviation(region_abbr) do
      {:ok, region} ->
        socket
        |> assign(region: region)
        |> cont()

      {:error, :region, :not_found} ->
        socket
        |> LiveView.put_flash(:error, "Region not found")
        |> LiveView.redirect(to: ~p"/")
        |> halt()
    end
  end

  def on_mount(:check_region, _params, _session, socket), do: {:cont, assign(socket, region: nil)}

  # Parse and validate the season from the URL
  #
  # Halts if the season is invalid.
  #
  def on_mount(:check_season, %{"season" => season_str}, _session, socket) do
    case Integer.parse(season_str) do
      {season, ""} ->
        socket
        |> assign(season: season)
        |> cont()

      _else ->
        socket
        |> LiveView.put_flash(:error, "Invalid season in the URL")
        |> LiveView.redirect(to: ~p"/")
        |> halt()
    end
  end

  def on_mount(:check_season, _params, _session, socket), do: {:cont, assign(socket, season: nil)}

  # Preload the current user from the session
  #
  def on_mount(:preload_user, _params, _session, socket) do
    case socket.assigns[:current_user] do
      %RM.Account.User{id: user_id} ->
        {:cont, assign(socket, current_user: get_user(user_id))}

      nil ->
        {:cont, assign(socket, current_user: nil)}
    end
  end

  # Require the current user to be a system-level admin
  #
  # Must be called after :preload_user.
  #
  def on_mount(:require_admin, _params, _session, socket) do
    user = socket.assigns[:current_user]

    if user && is_struct(user.admin, Account.Admin) do
      {:cont, socket}
    else
      socket
      |> LiveView.put_flash(:error, "You are not authorized to perform this action")
      |> LiveView.redirect(to: ~p"/")
      |> halt()
    end
  end

  # Require the current season to match the region's current season
  #
  # Must be called after :check_region and :check_season have run.
  #
  def on_mount(:require_current_season, _params, _session, socket) do
    season = socket.assigns[:season]
    region = socket.assigns[:region]

    if season == region.current_season do
      {:cont, socket}
    else
      league = socket.assigns[:local_league] || socket.assigns[:first_league]

      socket
      |> LiveView.put_flash(:error, "This page is only available for the current season")
      |> LiveView.redirect(to: url_for([season, region, league]))
      |> halt()
    end
  end

  # Require a valid season to be present in the URL
  #
  # Must be called after :setup_season has run.
  #
  def on_mount(:require_season, _params, _session, socket) do
    if socket.assigns[:season] do
      {:cont, socket}
    else
      socket =
        socket
        |> LiveView.put_flash(:error, "Invalid season in the URL")
        |> LiveView.redirect(to: ~p"/dashboard")

      {:halt, socket}
    end
  end

  # Require the current user to be authorized for an action on an assigned resource
  #
  # For example: on_mount {RMWeb.Live.Util, {:require, :team_update, :region}}
  # Must be called after :preload_user and after the resource assign has been set.
  #
  def on_mount({:require, action, assign_key}, _params, _session, socket)
      when is_atom(action) and is_atom(assign_key) do
    data = Map.fetch!(socket.assigns, assign_key)
    user = socket.assigns[:current_user]

    if RM.Account.Auth.can?(user, action, data) do
      {:cont, socket}
    else
      season = socket.assigns[:season]
      region = socket.assigns[:region]
      league = socket.assigns[:local_league] || socket.assigns[:first_league]

      socket
      |> LiveView.put_flash(:error, "You are not authorized to perform this action")
      |> LiveView.redirect(to: url_for([season, region, league]))
      |> halt()
    end
  end

  # Parse season from URL params, if present
  #
  def on_mount(:setup_season, params, _session, socket) do
    with {:ok, season_str} <- Map.fetch(params, "season"),
         {season, ""} <- Integer.parse(season_str) do
      {:cont, assign(socket, season: season)}
    else
      _ ->
        {:cont, socket}
    end
  end

  # Setup client timezone based on connection parameters, defaulting to "Etc/UTC" if not provided
  #
  def on_mount(:setup_timezone, _params, _session, socket) do
    timezone = LiveView.get_connect_params(socket)["timezone"] || "Etc/UTC"

    canonical_timezone =
      case TzExtra.canonical_time_zone_id(timezone) do
        {:ok, canonical} -> canonical
        _ -> "Etc/UTC"
      end

    Process.put(:client_timezone, canonical_timezone)
    {:cont, assign(socket, timezone: canonical_timezone)}
  end

  # Setup URI based on connection parameters
  #
  # See `push_query/2` for more information.
  #
  def on_mount(:setup_uri, _params, _session, socket) do
    socket =
      LiveView.attach_hook(socket, :setup_uri, :handle_params, fn _params, uri, socket ->
        {:cont, Component.assign(socket, lvu_uri: URI.parse(uri))}
      end)

    {:cont, socket}
  end
end
