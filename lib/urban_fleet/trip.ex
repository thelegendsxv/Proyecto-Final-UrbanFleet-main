defmodule UrbanFleet.Trip do
  use GenServer
  require Logger

  @moduledoc """
  GenServer que representa un viaje individual.
  Cada viaje es un proceso independiente que maneja su ciclo de vida.
  """

  @trip_duration 20_000 # 20 segundos en milisegundos

  # ==============================
  # CLIENT API
  # ==============================

  def start_link(trip_data) do
    GenServer.start_link(__MODULE__, trip_data, name: via_tuple(trip_data.id))
  end

  @doc """
  Obtiene el estado actual de un viaje
  """
  def get_state(trip_id) do
    GenServer.call(via_tuple(trip_id), :get_state)
  end

  @doc """
  Acepta un viaje (solo si está disponible)
  """
  def accept_trip(trip_id, driver_username) do
    GenServer.call(via_tuple(trip_id), {:accept_trip, driver_username})
  end

  @doc """
  Cancela un viaje (solo el cliente puede cancelar)
  """
  def cancel_trip(trip_id, client_username) do
    GenServer.call(via_tuple(trip_id), {:cancel_trip, client_username})
  end

  @doc """
  Lista todos los viajes disponibles
  """
  def list_available do
    Registry.select(UrbanFleet.TripRegistry, [{{:"$1", :"$2", :"$3"}, [], [{{:"$1", :"$2"}}]}])
    |> Enum.map(fn {_key, pid} ->
      try do
        if Process.alive?(pid) do
          GenServer.call(pid, :get_state, 5000)
        else
          nil
        end
      catch
        :exit, _ -> nil
      rescue
        _ -> nil
      end
    end)
    |> Enum.filter(fn
      %{status: :available} -> true
      _ -> false
    end)
  end

  # ==============================
  # SERVER CALLBACKS
  # ==============================

  @impl true
  def init(trip_data) do
    state = Map.merge(trip_data, %{
      status: :available,
      driver: nil,
      created_at: DateTime.utc_now(),
      started_at: nil,
      completed_at: nil,
      expiration_timer: nil
    })

    # Programar verificación de expiración y guardar referencia
    timer_ref = Process.send_after(self(), :check_expiration, @trip_duration)
    state = Map.put(state, :expiration_timer, timer_ref)

    Logger.info("Viaje #{state.id} creado: #{state.origin} → #{state.destination}")

    {:ok, state}
  end

  @impl true
  def handle_call(:get_state, _from, state) do
    {:reply, state, state}
  end

  @impl true
  def handle_call({:accept_trip, driver_username}, _from, %{status: :available} = state) do
    # Cancelar el timer de expiración ya que el viaje fue aceptado
    if state.expiration_timer do
      Process.cancel_timer(state.expiration_timer)
    end

    new_state = %{state |
      status: :in_progress,
      driver: driver_username,
      started_at: DateTime.utc_now(),
      expiration_timer: nil
    }

    # Programar completado del viaje
    Process.send_after(self(), :complete_trip, @trip_duration)

    Logger.info("Viaje #{state.id} aceptado por conductor #{driver_username}")

    {:reply, {:ok, new_state}, new_state}
  end

  @impl true
  def handle_call({:accept_trip, _driver_username}, _from, state) do
    {:reply, {:error, :trip_not_available}, state}
  end

  @impl true
  def handle_call({:cancel_trip, client_username}, _from, %{client: client, status: :in_progress} = state) do
    if client == client_username do
      # Solo permitir cancelar si está en progreso (ya fue aceptado por un conductor)
      Logger.info("Viaje #{state.id} cancelado por cliente #{client_username}")

      new_state = %{state |
        status: :cancelled,
        completed_at: DateTime.utc_now()
      }

      # Penalizar al cliente por cancelar
      UrbanFleet.UserManager.trip_cancelled_by_client(client_username, state.id)

      # Registrar resultado
      UrbanFleet.Persistence.log_trip_result(new_state)

      # Detener el GenServer
      {:stop, :normal, {:ok, :cancelled}, new_state}
    else
      {:reply, {:error, :unauthorized}, state}
    end
  end

  @impl true
  def handle_call({:cancel_trip, _client_username}, _from, state) do
    {:reply, {:error, :cannot_cancel}, state}
  end

  @impl true
  def handle_info(:check_expiration, %{status: :available} = state) do
    # Viaje expiró sin conductor - NO penalizar al cliente
    Logger.warn("Viaje #{state.id} expiró sin conductor - sin penalización")

    new_state = %{state |
      status: :expired,
      completed_at: DateTime.utc_now()
    }

    # NO llamar a trip_expired - solo registrar
    UrbanFleet.Persistence.log_trip_result(new_state)

    # Detener el GenServer
    {:stop, :normal, new_state}
  end

  @impl true
  def handle_info(:check_expiration, state) do
    # El viaje fue aceptado o ya procesado, ignorar el mensaje
    {:noreply, state}
  end

  @impl true
  def handle_info(:complete_trip, %{status: :in_progress} = state) do
    Logger.info("Viaje #{state.id} completado exitosamente")

    new_state = %{state |
      status: :completed,
      completed_at: DateTime.utc_now()
    }

    # Otorgar puntos a cliente y conductor
    UrbanFleet.UserManager.trip_completed(state.client, state.driver, state.id)

    # Registrar resultado
    UrbanFleet.Persistence.log_trip_result(new_state)

    # Detener el GenServer
    {:stop, :normal, new_state}
  end

  @impl true
  def handle_info(:complete_trip, state) do
    # El viaje fue cancelado o ya completado
    {:noreply, state}
  end

  # ==============================
  # FUNCIONES PRIVADAS
  # ==============================

  defp via_tuple(trip_id) do
    {:via, Registry, {UrbanFleet.TripRegistry, trip_id}}
  end
end
