defmodule TusClient.DeleteTest do
  @moduledoc false
  use ExUnit.Case, async: true
  import Plug.Conn

  alias TusClient.Delete

  setup do
    bypass = Bypass.open()
    {:ok, bypass: bypass}
  end

  test "request/1 204", %{bypass: bypass} do
    Bypass.expect_once(bypass, "DELETE", "/files/foobar", fn conn ->
      assert_version(conn)

      conn
      |> resp(204, "")
    end)

    assert :ok = Delete.request(file_url(bypass.port))
  end

  test "request/1 204 with custom headers", %{bypass: bypass} do
    Bypass.expect_once(bypass, "DELETE", "/files/foobar", fn conn ->
      assert ["bar"] = get_req_header(conn, "foo")
      assert_version(conn)

      conn
      |> resp(204, "")
    end)

    assert :ok = Delete.request(file_url(bypass.port), [{"foo", "bar"}])
  end

  test "request/1 404", %{bypass: bypass} do
    Bypass.expect_once(bypass, "DELETE", "/files/foobar", fn conn ->
      conn
      |> resp(404, "")
    end)

    assert {:error, :not_found} = Delete.request(file_url(bypass.port))
  end

  test "request/1 410", %{bypass: bypass} do
    Bypass.expect_once(bypass, "DELETE", "/files/foobar", fn conn ->
      conn
      |> resp(410, "")
    end)

    assert {:error, :not_found} = Delete.request(file_url(bypass.port))
  end

  test "request/1 500", %{bypass: bypass} do
    Bypass.expect_once(bypass, "DELETE", "/files/foobar", fn conn ->
      conn
      |> resp(500, "")
    end)

    assert {:error, :generic} = Delete.request(file_url(bypass.port))
  end

  test "request/1 transport error", %{bypass: _bypass} do
    assert {:error, :transport} = Delete.request(file_url(0))
  end

  test "request/1 302 redirect", %{bypass: bypass} do
    Bypass.expect_once(bypass, "DELETE", "/files/foobar", fn conn ->
      conn
      |> put_resp_header(
        "location",
        "http://localhost:#{bypass.port}/somewhere/foobar"
      )
      |> resp(302, "")
    end)

    Bypass.expect_once(bypass, "DELETE", "/somewhere/foobar", fn conn ->
      assert_version(conn)

      conn
      |> resp(204, "")
    end)

    assert :ok = Delete.request(file_url(bypass.port), [], follow_redirect: true)
  end

  defp file_url(port), do: "http://localhost:#{port}/files/foobar"

  defp assert_version(conn) do
    assert get_req_header(conn, "tus-resumable") == ["1.0.0"]
    conn
  end
end
