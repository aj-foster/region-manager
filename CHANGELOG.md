# Changelog

Notable changes to this project will be documented in this file.
Because this project does not utilize tagged releases, changes will be roughly grouped by date.

## 2026-10-31

You can now download or subscribe to calendars for league or region events.
Event resources now include team check-in lists and QR codes for match schedules and email signups.

Administrators can assign event directors to proposals, giving them access to manage those proposals.
Changes to a proposal after submission are tracked and shown to administrators.

## 2026-08-18

Region and league pages now show recent news, and sent messages can be browsed in an archive.
Administrators can draft, preview, and send email updates to subscribers, manage subscriptions, and set up region- or league-specific senders.
Coaches can manage their subscription preferences.

## 2026-05-27

Team records and imports are now associated with a season.
Hidden teams are omitted from public team lists and league statistics, and league assignments are carried forward when teams are imported for a new season.

## 2025-09-23

Event registration windows can now be scheduled farther in advance, and registration is prevented
outside the configured open period.

## 2025-01-21

Teams can submit videos for event awards.
Event settings control whether submissions are accepted and which award pool they are entered in; video submissions are also available through the API.

## 2025-01-01

Region and league pages now share unified views for teams, events, proposals, and venues, with navigation scoped to the selected season.
League administrators can manage league settings, registration, and team assignments from these views.

## 2024-10-01

Events now have public information pages with team registration, registration status, and waitlist settings.
Administrators can mark events as virtual, upload attachments to proposals, and update proposals after an event is published.

## 2024-09-04

Region and league administrators can view team and coach information and download team lists.
League leaders can also manage reusable venue details separately from event proposals.

## 2024-08-19

_Region Manager_ now has a complete workflow for proposing events:

* League administrators input information about venues and events
* Region administrators can see pending event proposals and download _Batch Create_ spreadsheets compatible with the _FIRST_ Tech Challenge cloud scoring system
* Once events are published by _FIRST_, they are automatically linked back to the original proposal

Event proposals give league administrators an opportunity to provide additional data beyond what _FIRST_ needs to publish an event.
Meanwhile, Region administrators benefit from tracking which events have already been submitted.

## 2024-07-01

_Region Manager_ now has an API located at `https://ftcregion.com/api`.
This API is versioned using date headers (`X-RM-API-Version: 2024-07-01`) and updates to the API will be communicated in this changelog.

Available in this first release (version `2024-07-01`):

* `"/"` — Base route (informational). Includes a list of all API versions available, including the latest version.
* `"/meta/seasons"` — Lists the seasons available in Region Manager.
* `"/meta/regions"` — Lists the regions available in Region Manager.

The following routes can be requested in a season-specific, or current-season way. For example, `"/r/:region"` and `"/s/:season/r/:region"` are equivalent if you pass a season matching the current season.

* `"/s/:season/r/:region”` — General information about the region. Includes statistics about number of teams, leagues, and events.
* `"/s/:season/r/:region/events"` — List events in the region. Currently unpaginated due to expected number of results. Mostly comprises information available from FIRST, but also peppers in some additional data available if the event was originally proposed in _Region Manager_. Also includes information about registered teams and a URL to register.
* `"/s/:season/r/:region/leagues"` — List leagues in the region.
* `"/s/:season/r/:region/teams"` — List teams in the region. Includes information about the team’s league assignment.

In addition to the API, _Region Manager_ also supports proposing events.
This includes the creation of reusable venue information.

## 2024-05-31

Teams can now register for events.
Registration does not yet support capacity, waitlists, or the ability to revoke a registration.

## 2024-05-24

Coaches and admins of a team can now see basic information about their team.
This includes details about the event readiness of the team, with explanations and (preliminary) links to correct common issues.

## 2024-04-29

Leagues and events now have registration settings attached to them.
The first setting available in the user interface allows league leaders to control whether teams can sign up for new events in _Region Manager_.
Behind the scenes, additional settings allow changing registration deadlines, creating a waitlist, and controlling the number of teams in attendance.

## 2024-02-13

_Region Manager_ now understands leagues based on data from the FTC Events API.
This data can be updated on-demand using a button in the same import interface as team data.
Team assignments to leagues is also filled in automatically.

Behind the scenes (not yet available in the interface) the application also understands events from the FTC Events API and has basic event registration settings.

## 2024-01-06

This is the start of change tracking.
In this initial release, _Region Manager_ supports basic identity-related tasks (login, logout, password reset, 2FA, email settings and confirmation).
It also allows importing team data using CSV exports from Tableau.
