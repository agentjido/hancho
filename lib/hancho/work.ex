defmodule Hancho.Work do
  @moduledoc "Work orders and the requirements captured for execution."

  use Ash.Domain, otp_app: :hancho

  resources do
    resource(Hancho.Work.WorkOrder)
  end
end
