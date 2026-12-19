defmodule Hancho.Execution.Run do
  use Ash.Resource, otp_app: :hancho, domain: Hancho.Execution, data_layer: AshSqlite.DataLayer

  sqlite do
    table("runs")
    repo(Hancho.Repo)
  end

  actions do
    defaults([:read])

    create :admit do
      accept([:id, :work_order_id, :workflow_revision_id, :execution_profile])
    end

    update :record_milestone do
      accept([:state])
      require_atomic?(false)
    end
  end

  attributes do
    attribute(:id, :string, primary_key?: true, allow_nil?: false)
    attribute(:workflow, :string, default: "hancho_work_order_v1", allow_nil?: false)
    attribute(:execution_profile, :string)

    attribute :state, :atom do
      constraints(one_of: [:admitted, :waiting, :completed, :failed])
      default(:admitted)
      allow_nil?(false)
    end

    create_timestamp(:admitted_at)
    update_timestamp(:updated_at)
  end

  relationships do
    belongs_to :work_order, Hancho.Work.WorkOrder do
      attribute_type(:string)
      allow_nil?(false)
    end

    has_one(:review, Hancho.Execution.Review)
    has_one(:outcome, Hancho.Execution.Outcome)
    belongs_to(:workflow_revision, Hancho.Flows.Revision)
  end
end
