defmodule UrbanFleet.UserManager do
  use GenServer
  require Logger

  @moduledoc """
  GenServer que maneja autenticación de usuarios y sistema de puntuación.
  """

  @users_file "data/users.dat"

  # ==============================
  # CLIENT API
  # ==============================

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, %{}, name: __MODULE__)
  end

  @doc """
  Registra un nuevo usuario o inicia sesión si ya existe
  """
  def register_or_login(username, password, role) do
    GenServer.call(__MODULE__, {:register_or_login, username, password, role})
  end

  @doc """
  Obtiene información de un usuario
  """
  def get_user(username) do
    GenServer.call(__MODULE__, {:get_user, username})
  end

  @doc """
  Obtiene la puntuación de un usuario
  """
  def get_score(username) do
    GenServer.call(__MODULE__, {:get_score, username})
  end

  @doc """
  Obtiene el ranking de usuarios
  """
  def get_ranking(role \\ nil) do
    GenServer.call(__MODULE__, {:get_ranking, role})
  end

  @doc """
  Notifica que un viaje fue completado
  """
  def trip_completed(client_username, driver_username, trip_id) do
    GenServer.cast(__MODULE__, {:trip_completed, client_username, driver_username, trip_id})
  end

  @doc """
  Notifica que un viaje fue cancelado por el cliente
  """
  def trip_cancelled_by_client(client_username, trip_id) do
    GenServer.cast(__MODULE__, {:trip_cancelled, client_username, trip_id})
  end

  # ==============================
  # SERVER CALLBACKS
  # ==============================

  @impl true
  def init(_) do
    users = load_users()
    Logger.info("UserManager inicializado con #{map_size(users)} usuarios")
    {:ok, users}
  end

  @impl true
  def handle_call({:register_or_login, username, password, role}, _from, users) do
    case Map.get(users, username) do
      nil ->
        # Registrar nuevo usuario
        new_user = %{
          username: username,
          password: hash_password(password),
          role: role,
          score: 0
        }
        new_users = Map.put(users, username, new_user)
        save_users(new_users)
        Logger.info("Nuevo usuario registrado: #{username} (#{role})")
        {:reply, {:ok, :registered, new_user}, new_users}

      user ->
        # Login de usuario existente
        if verify_password(password, user.password) do
          Logger.info("Usuario inició sesión: #{username}")
          {:reply, {:ok, :logged_in, user}, users}
        else
          {:reply, {:error, :invalid_password}, users}
        end
    end
  end

  @impl true
  def handle_call({:get_user, username}, _from, users) do
    user = Map.get(users, username)
    {:reply, user, users}
  end

  @impl true
  def handle_call({:get_score, username}, _from, users) do
    score = case Map.get(users, username) do
      nil -> {:error, :user_not_found}
      user -> {:ok, user.score}
    end
    {:reply, score, users}
  end

  @impl true
  def handle_call({:get_ranking, role}, _from, users) do
    ranking = users
    |> Map.values()
    |> Enum.filter(fn user ->
      is_nil(role) || user.role == role
    end)
    |> Enum.sort_by(& &1.score, :desc)
    |> Enum.take(10)

    {:reply, ranking, users}
  end

  @impl true
  def handle_cast({:trip_completed, client_username, driver_username, trip_id}, users) do
    Logger.info("Viaje #{trip_id} completado - otorgando puntos")

    new_users = users
    |> update_score(client_username, 10)
    |> update_score(driver_username, 15)

    save_users(new_users)
    {:noreply, new_users}
  end

  # FIX: Agregar el handler para :trip_cancelled
  @impl true
  def handle_cast({:trip_cancelled, client_username, trip_id}, users) do
    Logger.warning("Viaje #{trip_id} cancelado por cliente - penalizando")

    new_users = update_score(users, client_username, -5)
    save_users(new_users)
    {:noreply, new_users}
  end

  # ==============================
  # FUNCIONES PRIVADAS
  # ==============================

  defp update_score(users, username, points) do
    Map.update!(users, username, fn user ->
      %{user | score: user.score + points}
    end)
  end

  defp hash_password(password) do
    # Hash simple - en producción usar Argon2 o bcrypt
    :crypto.hash(:sha256, password) |> Base.encode64()
  end

  defp verify_password(password, hashed) do
    hash_password(password) == hashed
  end

  defp load_users do
    case File.read(@users_file) do
      {:ok, content} ->
        content
        |> String.split("\n", trim: true)
        |> Enum.map(&parse_user_line/1)
        |> Enum.filter(&(&1 != nil))
        |> Map.new(fn user -> {user.username, user} end)

      {:error, :enoent} ->
        Logger.info("Archivo de usuarios no existe, iniciando con base vacía")
        %{}

      {:error, reason} ->
        Logger.error("Error al cargar usuarios: #{inspect(reason)}")
        %{}
    end
  end

  defp parse_user_line(line) do
    case String.split(line, "|") do
      [username, role, password, score] ->
        %{
          username: username,
          role: String.to_atom(role),
          password: password,
          score: String.to_integer(score)
        }
      _ -> nil
    end
  end

  defp save_users(users) do
    content = users
    |> Map.values()
    |> Enum.map(fn user ->
      "#{user.username}|#{user.role}|#{user.password}|#{user.score}"
    end)
    |> Enum.join("\n")

    File.mkdir_p!("data")
    File.write!(@users_file, content <> "\n")
  end
end
