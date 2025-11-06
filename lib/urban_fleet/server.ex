defmodule UrbanFleet.Server do
  use GenServer
  require Logger

  # ==============================
  # CLIENT API
  # ==============================

  def start_link(_args) do
    GenServer.start_link(__MODULE__, %{}, name: :server)
  end

  # ==============================
  # SERVER CALLBACKS
  # ==============================

  @impl true
  def init(_) do
    Logger.info("UrbanFleet Server started")
    {:ok, %{sessions: %{}}}
  end

  @impl true
  def handle_call({:client_request, command}, _from, state) do
    response = process_client_command(command)
    {:reply, response, state}
  end

  # ==============================
  # PROCESAMIENTO DE COMANDOS
  # ==============================

  # LOGIN
  defp process_client_command({:login, username, password, role}) do
    case UrbanFleet.UserManager.register_or_login(username, password, role) do
      {:ok, :registered, _user} ->
        role_name = if role == :client, do: "cliente", else: "conductor"
        Logger.info("Usuario registrado: #{username} (#{role_name})")
        %{
          success: true,
          message: "✨ Bienvenido #{username}! Registrado como #{role_name}."
        }

      {:ok, :logged_in, _user} ->
        Logger.info("Usuario conectado: #{username}")
        %{
          success: true,
          message: "✅ Bienvenido de nuevo #{username}!"
        }

      {:error, :invalid_password} ->
        Logger.warn("Intento de login fallido: #{username}")
        %{
          success: false,
          message: "❌ Contraseña incorrecta"
        }
    end
  end

  # SOLICITAR VIAJE (cliente)
  defp process_client_command({:request_trip, username, origin, destination}) do
    case UrbanFleet.Location.validate_locations([origin, destination]) do
      :ok ->
        case UrbanFleet.TripSupervisor.create_trip(username, origin, destination) do
          {:ok, trip_id} ->
            Logger.info("Viaje creado: #{trip_id} por #{username}")
            %{
              success: true,
              message: """
              ✅ Viaje solicitado!

              ID: #{trip_id}
              Ruta: #{origin} → #{destination}
              Estado: Esperando conductor (expira en 20s)

              💡 Usa 'cancel #{trip_id}' para cancelar si ya fue aceptado
              """
            }

          {:error, reason} ->
            Logger.error("Error al crear viaje: #{inspect(reason)}")
            %{
              success: false,
              message: "❌ Error al crear el viaje: #{inspect(reason)}"
            }
        end

      {:error, invalid} ->
        %{
          success: false,
          message: "❌ Zonas inválidas: #{Enum.join(invalid, ", ")}\nUsa el comando 'zones' para ver las zonas disponibles."
        }
    end
  end

  # CANCELAR VIAJE (cliente)
  defp process_client_command({:cancel_trip, trip_id, client_username}) do
    try do
      case UrbanFleet.Trip.cancel_trip(trip_id, client_username) do
        {:ok, :cancelled} ->
          Logger.info("Viaje #{trip_id} cancelado por #{client_username}")
          %{
            success: true,
            message: """
            ✅ Viaje cancelado

            ⚠️  Has perdido -5 puntos por cancelar
            """
          }

        {:error, :unauthorized} ->
          %{
            success: false,
            message: "❌ No puedes cancelar un viaje que no es tuyo"
          }

        {:error, :cannot_cancel} ->
          %{
            success: false,
            message: "❌ Solo puedes cancelar viajes que ya fueron aceptados por un conductor"
          }

        {:error, reason} ->
          Logger.error("Error al cancelar viaje: #{inspect(reason)}")
          %{
            success: false,
            message: "❌ Error al cancelar el viaje: #{inspect(reason)}"
          }
      end
    catch
      :exit, {:noproc, _} ->
        %{
          success: false,
          message: "⚠️ El viaje ya no existe (fue completado o expiró)"
        }
      kind, reason ->
        Logger.error("Error inesperado al cancelar viaje: #{inspect(kind)} - #{inspect(reason)}")
        %{
          success: false,
          message: "❌ Error al cancelar el viaje. Intenta de nuevo."
        }
    end
  end

  # LISTAR VIAJES (conductor)
  defp process_client_command(:list_trips) do
    try do
      trips = UrbanFleet.Trip.list_available()

      if Enum.empty?(trips) do
        %{
          success: true,
          message: "🚫 No hay viajes disponibles en este momento"
        }
      else
        trips_text =
          trips
          |> Enum.map(fn trip ->
            """
            ─────────────────────────────────
            ID: #{trip.id}
            Cliente: #{trip.client}
            Ruta: #{trip.origin} → #{trip.destination}
            Creado: #{format_datetime(trip.created_at)}
            """
          end)
          |> Enum.join("\n")

        %{
          success: true,
          message: "\n🗺️  Viajes Disponibles\n" <> trips_text
        }
      end
    catch
      kind, reason ->
        Logger.error("Error al listar viajes: #{inspect(kind)} - #{inspect(reason)}")
        %{
          success: false,
          message: "❌ Error al obtener viajes disponibles. Intenta de nuevo."
        }
    end
  end

  # ACEPTAR VIAJE (conductor)
  defp process_client_command({:accept_trip, trip_id, driver_username}) do
    try do
      case UrbanFleet.Trip.accept_trip(trip_id, driver_username) do
        {:ok, trip} ->
          Logger.info("Viaje #{trip_id} aceptado por #{driver_username}")
          %{
            success: true,
            message: """
            ✅ Viaje aceptado!

            Cliente: #{trip.client}
            Ruta: #{trip.origin} → #{trip.destination}
            Duración: ~20 segundos
            Recompensa: +15 puntos al completar
            """
          }

        {:error, :trip_not_available} ->
          %{
            success: false,
            message: "⚠️ El viaje ya no está disponible (fue aceptado por otro conductor o expiró)"
          }

        {:error, reason} ->
          Logger.error("Error al aceptar viaje: #{inspect(reason)}")
          %{
            success: false,
            message: "❌ Error al aceptar el viaje: #{inspect(reason)}"
          }
      end
    catch
      :exit, {:noproc, _} ->
        %{
          success: false,
          message: "⚠️ El viaje ya no existe (fue completado o expiró)"
        }
      kind, reason ->
        Logger.error("Error inesperado al aceptar viaje: #{inspect(kind)} - #{inspect(reason)}")
        %{
          success: false,
          message: "❌ Error al aceptar el viaje. Intenta de nuevo."
        }
    end
  end

  # VER PUNTUACIÓN
  defp process_client_command({:get_score, username}) do
    case UrbanFleet.UserManager.get_score(username) do
      {:ok, score} ->
        %{
          success: true,
          message: "⭐ Tu puntuación: #{score} puntos"
        }

      {:error, :user_not_found} ->
        %{
          success: false,
          message: "❌ Usuario no encontrado"
        }
    end
  end

  # VER RANKING
  defp process_client_command({:ranking, role}) do
    ranking = UrbanFleet.UserManager.get_ranking(role)

    title = case role do
      nil -> "🏆 Ranking Global"
      :client -> "👥 Ranking de Clientes"
      :driver -> "🚗 Ranking de Conductores"
    end

    if Enum.empty?(ranking) do
      %{
        success: true,
        message: "📊 No hay usuarios registrados aún"
      }
    else
      ranking_text =
        ranking
        |> Enum.with_index(1)
        |> Enum.map(fn {user, rank} ->
          role_name = if user.role == :client, do: "Cliente", else: "Conductor"
          "#{rank}. #{user.username} (#{role_name}) - #{user.score} pts"
        end)
        |> Enum.join("\n")

      %{
        success: true,
        message: "\n#{title}\n" <> String.duplicate("═", 40) <> "\n" <> ranking_text <> "\n"
      }
    end
  end

  # LISTAR ZONAS
  defp process_client_command(:list_zones) do
    zones = UrbanFleet.Location.list_locations()

    zones_text =
      zones
      |> Enum.map(fn zone -> "  • #{zone}" end)
      |> Enum.join("\n")

    %{
      success: true,
      message: "\n📍 Zonas Disponibles\n" <> String.duplicate("═", 40) <> "\n" <> zones_text <> "\n"
    }
  end

  # COMANDO DESCONOCIDO
  defp process_client_command(_) do
    %{
      success: false,
      message: "❌ Comando no reconocido"
    }
  end

  # ==============================
  # HELPER FUNCTIONS
  # ==============================

  defp format_datetime(dt) do
    Calendar.strftime(dt, "%Y-%m-%d %H:%M:%S")
  end
end
