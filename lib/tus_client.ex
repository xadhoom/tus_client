defmodule TusClient do
  @moduledoc """
  A client for the https://tus.io resumable upload protocol.

  Supports:
  - Full upload via `upload/3`
  - Resuming interrupted uploads via `resume/3`
  - Cancelling uploads via `cancel/2`
  - Progress, completion, and error callbacks
  """
  alias TusClient.{Delete, Head, Options, Patch, Post}

  require Logger

  @type upload_error ::
          :file_error
          | :generic
          | :location
          | :not_found
          | :not_supported
          | :too_large
          | :too_many_errors
          | :transport
          | :unfulfilled_extensions

  @doc """
  Upload a file to a TUS server.

  ## Options

    * `:metadata` - map of metadata key/value pairs to send with the upload
    * `:max_retries` - max number of retries on patch errors (default: 3)
    * `:chunk_len` - chunk size in bytes (default: 4MB)
    * `:headers` - additional HTTP headers as a list of `{key, value}` tuples
    * `:ssl` - SSL options to pass to HTTPoison
    * `:follow_redirect` - whether to follow HTTP redirects (default: false)
    * `:on_progress` - callback `fn offset, total_size -> :ok end` called after each chunk
    * `:on_complete` - callback `fn location -> :ok end` called when upload finishes
    * `:on_error` - callback `fn reason, retry_nr -> :ok end` called before each retry
  """
  @spec upload(
          binary(),
          binary(),
          list(
            {:metadata, map()}
            | {:max_retries, integer()}
            | {:chunk_len, integer()}
            | {:headers, list()}
            | {:ssl, list()}
            | {:follow_redirect, boolean()}
            | {:on_progress, function()}
            | {:on_complete, function()}
            | {:on_error, function()}
          )
        ) :: {:ok, binary} | {:error, upload_error()}
  def upload(base_url, path, opts \\ []) do
    with {:ok, %{max_size: max_size}} <- Options.request(base_url, get_headers(opts), opts),
         :ok <- check_file_size(path, max_size),
         {:ok, %{location: loc}} <-
           Post.request(base_url, path, get_headers(opts), opts) do
      do_patch(loc, path, opts)
    end
  end

  @doc """
  Resume an interrupted upload by its location URL.

  Uses HEAD to discover the current offset, then continues from there.

  Accepts the same options as `upload/3` (except `:metadata` which is ignored).
  """
  @spec resume(binary(), binary(), list()) :: {:ok, binary()} | {:error, upload_error()}
  def resume(location, path, opts \\ []) do
    case Head.request(location, get_headers(opts), opts) do
      {:ok, %{upload_offset: offset}} ->
        total_size = file_size(path)

        if offset >= total_size do
          # Upload already complete
          call_progress(opts, offset, total_size)
          call_complete(opts, location)
          {:ok, location}
        else
          call_progress(opts, offset, total_size)

          location
          |> Patch.request(offset, path, get_headers(opts), opts)
          |> do_patch(location, path, opts, 0, offset)
        end

      {:error, :not_found} ->
        {:error, :not_found}

      {:error, reason} ->
        {:error, reason}
    end
  end

  @doc """
  Cancel an in-progress upload by sending a DELETE request.

  ## Options

    * `:headers` - additional HTTP headers
    * `:ssl` - SSL options
    * `:follow_redirect` - whether to follow HTTP redirects
  """
  @spec cancel(binary(), list()) :: :ok | {:error, upload_error()}
  def cancel(location, opts \\ []) do
    Delete.request(location, get_headers(opts), opts)
  end

  defp do_patch(location, path, opts) do
    total_size = file_size(path)
    call_progress(opts, 0, total_size)

    location
    |> Patch.request(0, path, get_headers(opts), opts)
    |> do_patch(location, path, opts, 1, 0)
  end

  defp do_patch({:ok, new_offset}, location, path, opts, _retry_nr, _offset) do
    total_size = file_size(path)
    call_progress(opts, new_offset, total_size)

    case total_size do
      ^new_offset ->
        call_complete(opts, location)
        {:ok, location}

      _ ->
        location
        |> Patch.request(new_offset, path, get_headers(opts), opts)
        |> do_patch(location, path, opts, 0, new_offset)
    end
  end

  defp do_patch({:error, reason}, location, path, opts, retry_nr, offset) do
    case get_max_retries(opts) do
      ^retry_nr ->
        Logger.error("Max retries reached, bailing out...")
        {:error, :too_many_errors}

      _ ->
        call_on_error(opts, reason, retry_nr)
        Logger.warning("Patch error #{inspect(reason)}, retrying...")

        location
        |> Patch.request(offset, path, get_headers(opts), opts)
        |> do_patch(location, path, opts, retry_nr + 1, offset)
    end
  end

  defp check_file_size(_path, nil), do: :ok

  defp check_file_size(path, max_size) do
    case File.stat(path) do
      {:ok, %{size: size}} when size > max_size -> {:error, :too_large}
      {:ok, _} -> :ok
      _ -> {:error, :file_error}
    end
  end

  defp file_size(path) do
    {:ok, %{size: size}} = File.stat(path)
    size
  end

  defp get_max_retries(opts) do
    opts
    |> Keyword.get(:max_retries, 3)
  end

  defp get_headers(opts) do
    opts |> Keyword.get(:headers, [])
  end

  # Callback helpers

  defp call_progress(opts, offset, total_size) do
    case Keyword.get(opts, :on_progress) do
      fun when is_function(fun, 2) -> fun.(offset, total_size)
      _ -> :ok
    end
  end

  defp call_complete(opts, location) do
    case Keyword.get(opts, :on_complete) do
      fun when is_function(fun, 1) -> fun.(location)
      _ -> :ok
    end
  end

  defp call_on_error(opts, reason, retry_nr) do
    case Keyword.get(opts, :on_error) do
      fun when is_function(fun, 2) -> fun.(reason, retry_nr)
      _ -> :ok
    end
  end
end
