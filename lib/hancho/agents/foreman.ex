defmodule Hancho.Agents.Foreman do
  @moduledoc "Admits one work order at a time for the shared execution resource."

  use Jido.Agent, name: "hancho_foreman"

  state do
    schema(
      Jido.Joi.object(%{
        active_run: Jido.Joi.string() |> Jido.Joi.nullable() |> Jido.Joi.default(nil)
      })
    )
  end

  routes do
    signal_source("/hancho/foreman")

    route "hancho.run.admit", as: :admit do
      action %{run_id: run_id},
        schema: Jido.Joi.object(%{run_id: Jido.Joi.string()}),
        context: context do
        active = context.agent_state.active_run

        if is_nil(active) or active == run_id do
          {:ok, %{active_run: run_id}}
        else
          {:error, {:resource_busy, active}}
        end
      end
    end

    route "hancho.run.release", as: :release do
      action %{run_id: run_id},
        schema: Jido.Joi.object(%{run_id: Jido.Joi.string()}),
        context: context do
        state = context.agent_state
        {:ok, if(state.active_run == run_id, do: %{active_run: nil}, else: state)}
      end
    end
  end
end
