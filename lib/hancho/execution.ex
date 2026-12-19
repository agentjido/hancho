defmodule Hancho.Execution do
  @moduledoc "Run milestones, review evidence and decisions, and delivery receipts."

  use Ash.Domain, otp_app: :hancho

  resources do
    resource(Hancho.Execution.Run)
    resource(Hancho.Execution.Review)
    resource(Hancho.Execution.Outcome)
  end
end
