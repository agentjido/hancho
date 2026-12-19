defmodule Hancho.Flows do
  @moduledoc "Drafts and immutable, selectable workflow revisions."

  use Ash.Domain, otp_app: :hancho

  resources do
    resource(Hancho.Flows.Draft)
    resource(Hancho.Flows.Revision)
    resource(Hancho.Flows.ProjectBinding)
  end
end
