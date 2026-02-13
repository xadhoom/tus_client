defmodule TusClientTest do
  @moduledoc false
  use ExUnit.Case, async: false
  import Plug.Conn

  alias TusClient

  setup do
    bypass = Bypass.open()
    {:ok, path} = random_file()

    on_exit(fn ->
      File.rm!(path)
    end)

    {:ok, bypass: bypass, tmp_file: path}
  end

  test "upload/3", %{bypass: bypass, tmp_file: path} do
    fname = random_file_name()
    data = "yaddayaddamohmoh"
    :ok = File.write!(path, data)

    Bypass.expect_once(bypass, "OPTIONS", "/files", fn conn ->
      conn
      |> put_resp_header("tus-version", "1.0.0")
      |> put_resp_header("tus-max-size", "1234")
      |> put_resp_header("tus-extension", "creation,expiration")
      |> resp(200, "")
    end)

    Bypass.expect_once(bypass, "POST", "/files", fn conn ->
      conn
      |> put_resp_header("location", endpoint_url(bypass.port) <> "/#{fname}")
      |> resp(201, "")
    end)

    {:ok, store_path} = random_file()

    Bypass.expect(bypass, "PATCH", "/files/#{fname}", fn conn ->
      {:ok, body, conn} = read_body(conn)
      File.write!(store_path, body, [:append])

      {:ok, %{size: new_offset}} = File.stat(store_path)

      conn
      |> put_resp_header("upload-offset", to_string(new_offset))
      |> resp(204, "")
    end)

    File.rm!(store_path)

    assert {:ok, _location} =
             TusClient.upload(endpoint_url(bypass.port), path, chunk_len: 4)
  end

  test "upload/3 with custom headers", %{bypass: bypass, tmp_file: path} do
    fname = random_file_name()
    data = "yaddayaddamohmoh"
    :ok = File.write!(path, data)

    Bypass.expect_once(bypass, "OPTIONS", "/files", fn conn ->
      assert ["bar"] = get_req_header(conn, "foo")

      conn
      |> put_resp_header("tus-version", "1.0.0")
      |> put_resp_header("tus-max-size", "1234")
      |> put_resp_header("tus-extension", "creation,expiration")
      |> resp(200, "")
    end)

    Bypass.expect_once(bypass, "POST", "/files", fn conn ->
      assert ["bar"] = get_req_header(conn, "foo")

      conn
      |> put_resp_header("location", endpoint_url(bypass.port) <> "/#{fname}")
      |> resp(201, "")
    end)

    {:ok, store_path} = random_file()

    Bypass.expect(bypass, "PATCH", "/files/#{fname}", fn conn ->
      assert ["bar"] = get_req_header(conn, "foo")

      {:ok, body, conn} = read_body(conn)
      File.write!(store_path, body, [:append])

      {:ok, %{size: new_offset}} = File.stat(store_path)

      conn
      |> put_resp_header("upload-offset", to_string(new_offset))
      |> resp(204, "")
    end)

    File.rm!(store_path)

    assert {:ok, _location} =
             TusClient.upload(
               endpoint_url(bypass.port),
               path,
               headers: [{"foo", "bar"}]
             )
  end

  test "upload/3 with errors on patch", %{bypass: bypass, tmp_file: path} do
    fname = random_file_name()
    data = "yaddayaddamohmoh"
    :ok = File.write!(path, data)

    {:ok, agent} = Agent.start_link(fn -> 0 end, name: __MODULE__)
    {:ok, store_path} = random_file()

    Bypass.expect_once(bypass, "OPTIONS", "/files", fn conn ->
      conn
      |> put_resp_header("tus-version", "1.0.0")
      |> put_resp_header("tus-max-size", "1234")
      |> put_resp_header("tus-extension", "creation,expiration")
      |> resp(200, "")
    end)

    Bypass.expect_once(bypass, "POST", "/files", fn conn ->
      conn
      |> put_resp_header("location", endpoint_url(bypass.port) <> "/#{fname}")
      |> resp(201, "")
    end)

    Bypass.expect(bypass, "PATCH", "/files/#{fname}", fn conn ->
      case Agent.get(agent, fn iter_nr -> iter_nr end) do
        0 ->
          # first time is ok
          Agent.update(agent, fn iter_nr -> iter_nr + 1 end)
          {:ok, body, conn} = read_body(conn)
          File.write!(store_path, body, [:append])

          {:ok, %{size: new_offset}} = File.stat(store_path)

          conn
          |> put_resp_header("upload-offset", to_string(new_offset))
          |> resp(204, "")

        1 ->
          # 2nd time error
          Agent.update(agent, fn iter_nr -> iter_nr + 1 end)

          conn
          |> resp(500, "")

        _ ->
          # then ok
          Agent.update(agent, fn iter_nr -> iter_nr + 1 end)
          {:ok, body, conn} = read_body(conn)
          File.write!(store_path, body, [:append])

          {:ok, %{size: new_offset}} = File.stat(store_path)

          conn
          |> put_resp_header("upload-offset", to_string(new_offset))
          |> resp(204, "")
      end
    end)

    File.rm!(store_path)

    assert {:ok, _location} = TusClient.upload(endpoint_url(bypass.port), path)
  end

  test "upload/3 with errors on patch and custom headers", %{
    bypass: bypass,
    tmp_file: path
  } do
    fname = random_file_name()
    data = "yaddayaddamohmoh"
    :ok = File.write!(path, data)

    {:ok, agent} = Agent.start_link(fn -> 0 end, name: __MODULE__)
    {:ok, store_path} = random_file()

    Bypass.expect_once(bypass, "OPTIONS", "/files", fn conn ->
      assert ["bar"] = get_req_header(conn, "foo")

      conn
      |> put_resp_header("tus-version", "1.0.0")
      |> put_resp_header("tus-max-size", "1234")
      |> put_resp_header("tus-extension", "creation,expiration")
      |> resp(200, "")
    end)

    Bypass.expect_once(bypass, "POST", "/files", fn conn ->
      assert ["bar"] = get_req_header(conn, "foo")

      conn
      |> put_resp_header("location", endpoint_url(bypass.port) <> "/#{fname}")
      |> resp(201, "")
    end)

    Bypass.expect(bypass, "PATCH", "/files/#{fname}", fn conn ->
      assert ["bar"] = get_req_header(conn, "foo")

      case Agent.get(agent, fn iter_nr -> iter_nr end) do
        0 ->
          # first time is ok
          Agent.update(agent, fn iter_nr -> iter_nr + 1 end)
          {:ok, body, conn} = read_body(conn)
          File.write!(store_path, body, [:append])

          {:ok, %{size: new_offset}} = File.stat(store_path)

          conn
          |> put_resp_header("upload-offset", to_string(new_offset))
          |> resp(204, "")

        1 ->
          # 2nd time error
          Agent.update(agent, fn iter_nr -> iter_nr + 1 end)

          conn
          |> resp(500, "")

        _ ->
          # then ok
          Agent.update(agent, fn iter_nr -> iter_nr + 1 end)
          {:ok, body, conn} = read_body(conn)
          File.write!(store_path, body, [:append])

          {:ok, %{size: new_offset}} = File.stat(store_path)

          conn
          |> put_resp_header("upload-offset", to_string(new_offset))
          |> resp(204, "")
      end
    end)

    File.rm!(store_path)

    assert {:ok, _location} =
             TusClient.upload(
               endpoint_url(bypass.port),
               path,
               headers: [{"foo", "bar"}]
             )
  end

  test "upload/3 too many errors", %{bypass: bypass, tmp_file: path} do
    fname = random_file_name()
    data = "yaddayaddamohmoh"
    :ok = File.write!(path, data)

    Bypass.expect_once(bypass, "OPTIONS", "/files", fn conn ->
      conn
      |> put_resp_header("tus-version", "1.0.0")
      |> put_resp_header("tus-max-size", "1234")
      |> put_resp_header("tus-extension", "creation,expiration")
      |> resp(200, "")
    end)

    Bypass.expect_once(bypass, "POST", "/files", fn conn ->
      conn
      |> put_resp_header("location", endpoint_url(bypass.port) <> "/#{fname}")
      |> resp(201, "")
    end)

    Bypass.expect(bypass, "PATCH", "/files/#{fname}", fn conn ->
      conn
      |> resp(500, "")
    end)

    assert {:error, :too_many_errors} =
             TusClient.upload(endpoint_url(bypass.port), path)
  end

  # --- Resume tests ---

  test "resume/3 resumes from server offset", %{bypass: bypass, tmp_file: path} do
    fname = random_file_name()
    data = "yaddayaddamohmoh"
    :ok = File.write!(path, data)
    data_size = byte_size(data)

    # HEAD returns offset 4 (first 4 bytes already uploaded)
    Bypass.expect_once(bypass, "HEAD", "/files/#{fname}", fn conn ->
      conn
      |> put_resp_header("upload-offset", "4")
      |> put_resp_header("upload-length", to_string(data_size))
      |> put_resp_header("cache-control", "no-store")
      |> resp(200, "")
    end)

    {:ok, store_path} = random_file()
    # Pre-fill store with first 4 bytes to simulate partial upload
    File.write!(store_path, "yadd")

    Bypass.expect(bypass, "PATCH", "/files/#{fname}", fn conn ->
      {:ok, body, conn} = read_body(conn)
      File.write!(store_path, body, [:append])

      {:ok, %{size: new_offset}} = File.stat(store_path)

      conn
      |> put_resp_header("upload-offset", to_string(new_offset))
      |> resp(204, "")
    end)

    location = endpoint_url(bypass.port) <> "/#{fname}"

    assert {:ok, ^location} =
             TusClient.resume(location, path, chunk_len: 4)

    # Verify the final stored data matches original
    assert File.read!(store_path) == "yadd" <> String.slice(data, 4..-1//1)

    File.rm!(store_path)
  end

  test "resume/3 returns not_found when upload is gone", %{bypass: bypass, tmp_file: path} do
    fname = random_file_name()
    data = "yaddayaddamohmoh"
    :ok = File.write!(path, data)

    Bypass.expect_once(bypass, "HEAD", "/files/#{fname}", fn conn ->
      conn
      |> resp(404, "")
    end)

    location = endpoint_url(bypass.port) <> "/#{fname}"

    assert {:error, :not_found} = TusClient.resume(location, path)
  end

  test "resume/3 returns ok immediately when upload is already complete", %{
    bypass: bypass,
    tmp_file: path
  } do
    fname = random_file_name()
    data = "yaddayaddamohmoh"
    :ok = File.write!(path, data)
    data_size = byte_size(data)

    # HEAD returns offset == file size (upload is already done)
    Bypass.expect_once(bypass, "HEAD", "/files/#{fname}", fn conn ->
      conn
      |> put_resp_header("upload-offset", to_string(data_size))
      |> put_resp_header("upload-length", to_string(data_size))
      |> put_resp_header("cache-control", "no-store")
      |> resp(200, "")
    end)

    location = endpoint_url(bypass.port) <> "/#{fname}"

    # Should not attempt any PATCH — just return ok
    assert {:ok, ^location} = TusClient.resume(location, path)
  end

  # --- Cancel tests ---

  test "cancel/2 sends DELETE", %{bypass: bypass, tmp_file: _path} do
    fname = random_file_name()

    Bypass.expect_once(bypass, "DELETE", "/files/#{fname}", fn conn ->
      conn
      |> resp(204, "")
    end)

    location = endpoint_url(bypass.port) <> "/#{fname}"
    assert :ok = TusClient.cancel(location)
  end

  test "cancel/2 returns not_found", %{bypass: bypass, tmp_file: _path} do
    fname = random_file_name()

    Bypass.expect_once(bypass, "DELETE", "/files/#{fname}", fn conn ->
      conn
      |> resp(404, "")
    end)

    location = endpoint_url(bypass.port) <> "/#{fname}"
    assert {:error, :not_found} = TusClient.cancel(location)
  end

  # --- Callback tests ---

  test "upload/3 calls on_progress callback", %{bypass: bypass, tmp_file: path} do
    fname = random_file_name()
    data = "yaddayaddamohmoh"
    :ok = File.write!(path, data)
    data_size = byte_size(data)

    test_pid = self()

    Bypass.expect_once(bypass, "OPTIONS", "/files", fn conn ->
      conn
      |> put_resp_header("tus-version", "1.0.0")
      |> put_resp_header("tus-max-size", "1234")
      |> put_resp_header("tus-extension", "creation,expiration")
      |> resp(200, "")
    end)

    Bypass.expect_once(bypass, "POST", "/files", fn conn ->
      conn
      |> put_resp_header("location", endpoint_url(bypass.port) <> "/#{fname}")
      |> resp(201, "")
    end)

    {:ok, store_path} = random_file()

    Bypass.expect(bypass, "PATCH", "/files/#{fname}", fn conn ->
      {:ok, body, conn} = read_body(conn)
      File.write!(store_path, body, [:append])

      {:ok, %{size: new_offset}} = File.stat(store_path)

      conn
      |> put_resp_header("upload-offset", to_string(new_offset))
      |> resp(204, "")
    end)

    File.rm!(store_path)

    on_progress = fn offset, total ->
      send(test_pid, {:progress, offset, total})
    end

    assert {:ok, _location} =
             TusClient.upload(endpoint_url(bypass.port), path,
               chunk_len: 4,
               on_progress: on_progress
             )

    # Should have received the initial progress (0) + multiple chunk progress messages
    assert_received {:progress, 0, ^data_size}
    # Final progress should equal total
    assert_received {:progress, ^data_size, ^data_size}
  end

  test "upload/3 calls on_complete callback", %{bypass: bypass, tmp_file: path} do
    fname = random_file_name()
    data = "yaddayaddamohmoh"
    :ok = File.write!(path, data)

    test_pid = self()

    Bypass.expect_once(bypass, "OPTIONS", "/files", fn conn ->
      conn
      |> put_resp_header("tus-version", "1.0.0")
      |> put_resp_header("tus-max-size", "1234")
      |> put_resp_header("tus-extension", "creation,expiration")
      |> resp(200, "")
    end)

    location = endpoint_url(bypass.port) <> "/#{fname}"

    Bypass.expect_once(bypass, "POST", "/files", fn conn ->
      conn
      |> put_resp_header("location", location)
      |> resp(201, "")
    end)

    {:ok, store_path} = random_file()

    Bypass.expect(bypass, "PATCH", "/files/#{fname}", fn conn ->
      {:ok, body, conn} = read_body(conn)
      File.write!(store_path, body, [:append])

      {:ok, %{size: new_offset}} = File.stat(store_path)

      conn
      |> put_resp_header("upload-offset", to_string(new_offset))
      |> resp(204, "")
    end)

    File.rm!(store_path)

    on_complete = fn loc ->
      send(test_pid, {:complete, loc})
    end

    assert {:ok, ^location} =
             TusClient.upload(endpoint_url(bypass.port), path,
               chunk_len: 4,
               on_complete: on_complete
             )

    assert_received {:complete, ^location}
  end

  test "upload/3 calls on_error callback before retry", %{bypass: bypass, tmp_file: path} do
    fname = random_file_name()
    data = "yaddayaddamohmoh"
    :ok = File.write!(path, data)

    test_pid = self()
    {:ok, agent} = Agent.start_link(fn -> 0 end)
    {:ok, store_path} = random_file()

    Bypass.expect_once(bypass, "OPTIONS", "/files", fn conn ->
      conn
      |> put_resp_header("tus-version", "1.0.0")
      |> put_resp_header("tus-max-size", "1234")
      |> put_resp_header("tus-extension", "creation,expiration")
      |> resp(200, "")
    end)

    Bypass.expect_once(bypass, "POST", "/files", fn conn ->
      conn
      |> put_resp_header("location", endpoint_url(bypass.port) <> "/#{fname}")
      |> resp(201, "")
    end)

    Bypass.expect(bypass, "PATCH", "/files/#{fname}", fn conn ->
      case Agent.get(agent, fn n -> n end) do
        0 ->
          # First PATCH fails
          Agent.update(agent, fn n -> n + 1 end)
          conn |> resp(500, "")

        _ ->
          # Subsequent succeed
          Agent.update(agent, fn n -> n + 1 end)
          {:ok, body, conn} = read_body(conn)
          File.write!(store_path, body, [:append])

          {:ok, %{size: new_offset}} = File.stat(store_path)

          conn
          |> put_resp_header("upload-offset", to_string(new_offset))
          |> resp(204, "")
      end
    end)

    File.rm!(store_path)

    on_error = fn reason, retry_nr ->
      send(test_pid, {:error_callback, reason, retry_nr})
    end

    assert {:ok, _location} =
             TusClient.upload(endpoint_url(bypass.port), path, on_error: on_error)

    # Should have been called once with retry_nr 1 (first retry attempt)
    assert_received {:error_callback, :generic, 1}
  end

  # --- Max size pre-check tests ---

  test "upload/3 rejects file exceeding server max_size", %{bypass: bypass, tmp_file: path} do
    # Write a file larger than the server's max_size
    data = String.duplicate("x", 100)
    :ok = File.write!(path, data)

    Bypass.expect_once(bypass, "OPTIONS", "/files", fn conn ->
      conn
      |> put_resp_header("tus-version", "1.0.0")
      |> put_resp_header("tus-max-size", "10")
      |> put_resp_header("tus-extension", "creation,expiration")
      |> resp(200, "")
    end)

    # POST should never be called since we fail early
    assert {:error, :too_large} = TusClient.upload(endpoint_url(bypass.port), path)
  end

  defp endpoint_url(port), do: "http://localhost:#{port}/files"

  defp random_file do
    path = "/tmp/#{random_file_name()}"
    File.write!(path, "yadda")
    {:ok, path}
  end

  defp random_file_name do
    Base.hex_encode32(
      :crypto.strong_rand_bytes(8),
      case: :lower,
      padding: false
    )
  end
end
