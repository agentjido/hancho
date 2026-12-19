defmodule HanchoWeb.FlowAccess do
  @moduledoc false

  import Plug.Conn

  def init(opts), do: opts

  def call(conn, _opts) do
    if allowed?(conn), do: conn, else: conn |> send_resp(404, "Not found") |> halt()
  end

  def allowed?(conn), do: Hancho.Flows.Library.enabled?() and loopback?(conn)

  def loopback?(%Plug.Conn{remote_ip: ip}) do
    match?({127, _, _, _}, ip) or ip == {0, 0, 0, 0, 0, 0, 0, 1}
  end
end
