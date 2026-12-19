defmodule Hancho.Agents.Project do
  @moduledoc "Loads work requests from the project source and admits known work kinds."

  use Jido.Agent, name: "hancho_project"

  topology do
    agent(:foreman, Hancho.Agents.Foreman)
  end

  routes do
    signal_source("/hancho/project")

    route "hancho.order.load", as: :load_order do
      action %{project: project, order_id: order_id},
        schema: Jido.Joi.object(%{project: Jido.Joi.string(), order_id: Jido.Joi.string()}) do
        source = Application.fetch_env!(:hancho, :work_source)

        with {:ok, order} <- source.fetch(project, order_id) do
          if order.kind in ["software", "research"] do
            {:ok, order |> Map.from_struct() |> Map.reject(fn {_key, value} -> is_nil(value) end)}
          else
            {:error, :unsupported_work_kind}
          end
        end
      end

      state(:unchanged)
      reply("hancho.order.loaded", from: output())
    end
  end
end
