defmodule MessagingWeb.Router do
  use MessagingWeb, :router

  pipeline :api do
    plug :accepts, ["json"]
  end

  pipeline :authed do
    plug MessagingWeb.Plugs.AuthPipeline
  end

  # Public health probe — used by the ALB target group + container
  # orchestrator. No auth, no rate limit.
  scope "/api/v1", MessagingWeb do
    pipe_through :api
    get "/health", HealthController, :show
  end

  scope "/api/v1/auth", MessagingWeb do
    pipe_through :api

    post "/request_otp", AuthController, :request_otp
    post "/verify_otp", AuthController, :verify_otp
    post "/refresh", AuthController, :refresh
    post "/redeem_device_link", AuthController, :redeem_device_link
  end

  scope "/api/v1/auth", MessagingWeb do
    pipe_through [:api, :authed]

    post "/logout", AuthController, :logout
  end

  scope "/api/v1", MessagingWeb do
    pipe_through [:api, :authed]

    get "/me", UserController, :me
    patch "/me", UserController, :update_me

    # Direct (1:1) conversations
    post "/conversations/direct", ConversationController, :create_direct

    # Groups
    post "/groups", GroupController, :create
    get "/groups/:id", GroupController, :show
    patch "/groups/:id", GroupController, :update
    post "/groups/:id/members", GroupController, :add_member
    delete "/groups/:id/members/:user_id", GroupController, :remove_member
    patch "/groups/:id/members/:user_id", GroupController, :change_role
    post "/groups/:id/invites", GroupController, :create_invite

    # Invites
    post "/invites/:token/redeem", GroupController, :redeem_invite

    # Media
    post "/media/uploads", MediaController, :create_upload
    post "/media/uploads/:id/complete", MediaController, :complete_upload
    get "/media/:id/url", MediaController, :download_url

    # E2E identity & conversation keys
    post "/me/keys", KeysController, :upsert_my_key
    get "/users/:id/keys", KeysController, :show_user_key
    post "/users/lookup_keys", KeysController, :lookup_keys
    post "/conversations/:id/keys", KeysController, :post_wrapped_keys
    get "/conversations/:id/keys", KeysController, :my_wrapped_keys
    get "/conversations/:id/keys/missing", KeysController, :missing_recipients

    # Push notifications
    post "/me/push_devices", PushController, :register
    delete "/me/push_devices/:token", PushController, :unregister

    # Linked devices (Phase 12)
    get "/me/devices", DevicesController, :index
    delete "/me/devices/:id", DevicesController, :delete
    post "/me/device_links", DevicesController, :create_link

    # Calls (Phase 11)
    get "/me/calls", CallsController, :index
    post "/conversations/:id/calls", CallsController, :start
    get "/calls/:id", CallsController, :show
    post "/calls/:id/join", CallsController, :join
    post "/calls/:id/decline", CallsController, :decline
    post "/calls/:id/end", CallsController, :end_call

    # Trust & Safety (Phase 14)
    get "/me/blocks", ModerationController, :list_blocks
    post "/me/blocks", ModerationController, :block
    delete "/me/blocks/:user_id", ModerationController, :unblock
    post "/reports", ModerationController, :create_report

    # Privacy (Phase 14) — GDPR data export + account deletion
    get "/me/export", PrivacyController, :export
    delete "/me/account", PrivacyController, :delete_account

    # Admin moderation (Phase 14) — gated by RequireAdmin plug inside the controller
    get "/admin/reports", AdminController, :list_reports
    patch "/admin/reports/:id", AdminController, :review_report
    post "/admin/users/:id/suspend", AdminController, :suspend
    post "/admin/users/:id/unsuspend", AdminController, :unsuspend
  end

  if Application.compile_env(:messaging, :dev_routes) do
    import Phoenix.LiveDashboard.Router

    scope "/dev" do
      pipe_through [:fetch_session, :protect_from_forgery]

      live_dashboard "/dashboard", metrics: MessagingWeb.Telemetry
      forward "/mailbox", Plug.Swoosh.MailboxPreview
    end
  end
end
