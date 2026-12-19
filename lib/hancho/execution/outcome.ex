defmodule Hancho.Execution.Outcome do
  use Ash.Resource, otp_app: :hancho, domain: Hancho.Execution, data_layer: AshSqlite.DataLayer

  sqlite do
    table("outcomes")
    repo(Hancho.Repo)
  end

  actions do
    defaults([:read])

    create :record_delivery do
      accept([:run_id, :receipt])
    end
  end

  attributes do
    attribute(:run_id, :string, primary_key?: true, allow_nil?: false)
    attribute(:receipt, :string, allow_nil?: false)

    create_timestamp(:delivered_at)
  end

  relationships do
    belongs_to(:run, Hancho.Execution.Run, define_attribute?: false, allow_nil?: false)
  end
end
