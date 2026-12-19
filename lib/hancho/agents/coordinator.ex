defmodule Hancho.Agents.Coordinator do
  @moduledoc "Routes requests to projects in the factory."

  use Jido.Agent, name: "hancho_coordinator"

  topology do
    agent(:demo, Hancho.Agents.Project)
  end

  routes do
    signal_source("/hancho/coordinator")

    route "hancho.project.select", as: :select_project do
      action %{project: project}, schema: Jido.Joi.object(%{project: Jido.Joi.string()}) do
        with {:ok, _} <- Hancho.Projects.fetch_project(project), do: {:ok, %{project: project}}
      end

      state(:unchanged)
      reply("hancho.project.selected", from: output())
    end
  end
end
