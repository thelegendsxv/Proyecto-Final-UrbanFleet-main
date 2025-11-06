defmodule UrbanFleet.TripSupervisor do
  use DynamicSupervisor
  require Logger

  @moduledoc """
  DynamicSupervisor que gestiona procesos de viajes.
  Cada viaje es un proceso hijo supervisado dinámicamente.
  """

  # ==============================
  # CLIENT API
  # ==============================

  def start_link(init_arg) do
    DynamicSupervisor.start_link(__MODULE__, init_arg, name: __MODULE__)
  end

  @doc """
  Crea un nuevo proceso de viaje bajo supervisión.
  Retorna {:ok, trip_id} o {:error, reason}
  """
  def create_trip(client_username, origin, destination) do
    trip_id = generate_trip_id()

    trip_data = %{
      id: trip_id,
      client: client_username,
      origin: origin,
      destination: destination
    }

    # FIX CRÍTICO: Especificar :temporary para que NO se reinicie automáticamente
    child_spec = %{
      id: trip_id,
      start: {UrbanFleet.Trip, :start_link, [trip_data]},
      restart: :temporary  # <-- ESTO ES LA SOLUCIÓN
    }

    case DynamicSupervisor.start_child(__MODULE__, child_spec) do
      {:ok, _pid} ->
        Logger.info("Viaje #{trip_id} creado exitosamente")
        {:ok, trip_id}
      {:error, reason} ->
        Logger.error("Error al crear viaje: #{inspect(reason)}")
        {:error, reason}
    end
  end

  @doc """
  Lista todos los viajes activos
  """
  def list_all_trips do
    DynamicSupervisor.which_children(__MODULE__)
    |> Enum.map(fn {_, pid, _, _} ->
      try do
        if Process.alive?(pid) do
          GenServer.call(pid, :get_state)
        else
          nil
        end
      rescue
        _ -> nil
      end
    end)
    |> Enum.filter(&(&1 != nil))
  end

  @doc """
  Cuenta los viajes activos
  """
  def count_trips do
    DynamicSupervisor.count_children(__MODULE__)
  end

  # ==============================
  # SERVER CALLBACKS
  # ==============================

  @impl true
  def init(_init_arg) do
    DynamicSupervisor.init(strategy: :one_for_one)
  end

  # ==============================
  # FUNCIONES PRIVADAS
  # ==============================

  defp generate_trip_id do
    timestamp = :os.system_time(:millisecond)
    random = :rand.uniform(9999)
    "trip_#{timestamp}_#{random}"
  end
end
