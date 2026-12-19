defmodule Hancho.Execution.Review do
  use Ash.Resource, otp_app: :hancho, domain: Hancho.Execution, data_layer: AshSqlite.DataLayer

  sqlite do
    table("reviews")
    repo(Hancho.Repo)
  end

  actions do
    defaults([:read])

    create :request do
      accept([:run_id, :evidence_summary, :evidence_artifact])
    end

    update :decide do
      accept([:decision])
      require_atomic?(false)
    end
  end

  attributes do
    attribute(:run_id, :string, primary_key?: true, allow_nil?: false)
    attribute(:evidence_summary, :string, allow_nil?: false)
    attribute(:evidence_artifact, :string, allow_nil?: false)
    attribute(:decision, :string, constraints: [match: ~r/\A(?:approve|reject)\z/])

    create_timestamp(:requested_at)
    update_timestamp(:updated_at)
  end

  relationships do
    belongs_to(:run, Hancho.Execution.Run, define_attribute?: false, allow_nil?: false)
  end
end
