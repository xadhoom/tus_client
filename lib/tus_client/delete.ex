defmodule TusClient.Delete do
  @moduledoc false
  alias TusClient.Utils

  require Logger

  def request(url, headers \\ [], opts \\ []) do
    hdrs =
      headers
      |> Utils.add_version_hdr()
      |> Enum.uniq()

    url
    |> HTTPoison.delete(hdrs, Utils.httpoison_opts([], opts))
    |> Utils.maybe_follow_redirect(&parse/1, &request(&1, headers, opts))
  end

  defp parse({:ok, %{status_code: 204}}) do
    :ok
  end

  defp parse({:ok, %{status_code: status}}) when status in [404, 410] do
    {:error, :not_found}
  end

  defp parse({:ok, resp}) do
    Logger.error("DELETE response not handled: #{inspect(resp)}")
    {:error, :generic}
  end

  defp parse({:error, err}) do
    Logger.error("DELETE request failed: #{inspect(err)}")
    {:error, :transport}
  end
end
