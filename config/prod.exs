import Config

config :rm, RMWeb.Endpoint, cache_static_manifest: "priv/static/cache_manifest.json"

#
# Dependencies
#

config :appsignal, :config,
  # Sheer throughput from region websites would use all of AppSignal's requests
  ignore_actions: [
    "RMWeb.RegionController#events",
    "RMWeb.RegionController#teams",
    "RMWeb.RegionController#videos",
    "Keila.Mailings.CampaignRenderRescueWorker#perform",
    "Keila.Mailings.DeliverScheduledCampaignsWorker#perform",
    "RM.Email.CampaignRenderRescueWorker#perform"
  ]

config :rm, RM.System.AppsignalSampler, rates: %{RMWeb.TeamLive.Show => 10}

config :logger, level: :info

config :swoosh, api_client: Swoosh.ApiClient.Finch, finch_name: RM.Finch
