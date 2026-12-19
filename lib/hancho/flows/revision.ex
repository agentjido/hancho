defmodule Hancho.Flows.Revision do
  use Ash.Resource, otp_app: :hancho, domain: Hancho.Flows, data_layer: AshSqlite.DataLayer

  sqlite do
    table("flow_revisions")
    repo(Hancho.Repo)
  end

  actions do
    defaults([:read])

    create :publish do
      accept([:draft_id, :number, :graph, :layout, :payload, :digest])
    end
  end

  attributes do
    uuid_primary_key(:id)
    attribute(:number, :integer, allow_nil?: false)
    attribute(:graph, :map, allow_nil?: false)
    attribute(:layout, :map, allow_nil?: false)
    attribute(:payload, :string, allow_nil?: false)
    attribute(:digest, :string, allow_nil?: false)
    create_timestamp(:published_at)
  end

  relationships do
    belongs_to(:draft, Hancho.Flows.Draft, allow_nil?: false)
  end

  identities do
    identity(:unique_number, [:draft_id, :number])
  end
end
