ExUnit.start()
Ecto.Adapters.SQL.Sandbox.mode(Messaging.Repo, :manual)

# Mock SMS adapter — concrete behaviour is defined in lib/messaging/sms/adapter.ex
Mox.defmock(Messaging.SMS.MockAdapter, for: Messaging.SMS.Adapter)
Application.put_env(:messaging, :sms_adapter, Messaging.SMS.MockAdapter)
