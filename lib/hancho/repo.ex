defmodule Hancho.Repo do
  use AshSqlite.Repo, otp_app: :hancho

  @impl true
  def min_sqlite_version, do: Version.parse!("3.35.0")
end
