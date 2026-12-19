defmodule Hancho.Work.WorkOrder do
  @moduledoc "Immutable copy of the work order admitted by the Foreman."

  use Ash.Resource, otp_app: :hancho, domain: Hancho.Work, data_layer: AshSqlite.DataLayer

  sqlite do
    table("work_orders")
    repo(Hancho.Repo)

    references do
      reference(:owning_project, ignore?: true)
    end
  end

  actions do
    defaults([:read])

    create :capture do
      accept([
        :id,
        :external_id,
        :project,
        :kind,
        :title,
        :requirements,
        :acceptance,
        :source_revision,
        :source,
        :source_url
      ])
    end
  end

  attributes do
    attribute(:id, :string, primary_key?: true, allow_nil?: false)
    attribute(:external_id, :string, allow_nil?: false)
    attribute(:project, :string, allow_nil?: false)
    attribute(:kind, :string, allow_nil?: false)
    attribute(:title, :string, allow_nil?: false)
    attribute(:requirements, :string, allow_nil?: false)
    attribute(:acceptance, :string, allow_nil?: false)
    attribute(:source_revision, :string, allow_nil?: false)
    attribute(:source, :string)
    attribute(:source_url, :string)

    create_timestamp(:captured_at)
  end

  identities do
    identity(:source_order, [:project, :external_id])
  end

  relationships do
    belongs_to :owning_project, Hancho.Projects.Project do
      define_attribute?(false)
      source_attribute(:project)
      destination_attribute(:slug)
    end

    has_many(:runs, Hancho.Execution.Run)
  end
end
