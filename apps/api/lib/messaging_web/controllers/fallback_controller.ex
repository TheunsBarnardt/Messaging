defmodule MessagingWeb.FallbackController do
  use MessagingWeb, :controller

  def call(conn, {:error, status, payload}) when is_atom(status) do
    body =
      case payload do
        msg when is_binary(msg) -> %{error: %{code: to_string(status), message: msg}}
        %{} = errors -> %{error: %{code: to_string(status), errors: errors}}
      end

    conn
    |> put_status(status)
    |> json(body)
  end

  def call(conn, {:error, %Ecto.Changeset{}}) do
    conn
    |> put_status(:unprocessable_entity)
    |> json(%{error: %{code: "validation_failed"}})
  end
end
