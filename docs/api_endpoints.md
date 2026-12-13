# API Endpoints

This diagram illustrates the API endpoints structure of the Split game application, showing the available routes for interacting with the system.

```mermaid
graph TD
    API[API v1]

    API --> Users[Users]
    API --> Rooms[Rooms]
    API --> Games[Games]
    API --> Bots[Bots]

    Users --> CreateUser[POST /users]
    Users --> LoginAsVisitor[POST /users/login-as-visitor]
    Users --> LoginViaGaas[POST /users/login-via-gaas-token]
    Users --> GetMe[GET /me]

    Rooms --> ListRooms[GET /rooms]
    Rooms --> GetRoom[GET /rooms/:id]
    Rooms --> CreateRoom[POST /rooms]
    Rooms --> CloseRoom[POST /rooms/:id/close]
    Rooms --> KnockKnock[GET /rooms/:id/knock-knock]
    Rooms --> AddAI[POST /rooms/:id/ai_players]

    Games --> GetGame[GET /games/:id]
    Games --> CreateGame[POST /games]
    Games --> EndGame[DELETE /games/:id]
```

## API Endpoints Description

### User Management

- **POST /api/v1/users**: Create a new user
- **POST /api/v1/users/login-as-visitor**: Login as a visitor (guest user)
- **POST /api/v1/users/login-via-gaas-token**: Login using a GaaS (Game as a Service) token
- **GET /api/v1/me**: Get current user information

### Room Management

- **GET /api/v1/rooms**: List all available rooms
- **GET /api/v1/rooms/:id**: Get details of a specific room
- **POST /api/v1/rooms**: Create a new room
- **POST /api/v1/rooms/:id/close**: Close a room
- **GET /api/v1/rooms/:id/knock-knock**: Get a token to subscribe to a room's channel
- **POST /api/v1/rooms/:id/ai_players**: Add an AI player to a room

### Game Management

- **GET /api/v1/games/:id**: Get details of a specific game
- **POST /api/v1/games**: GaaS entry point. Creates a *new room* and returns its
  URL. Despite the name it does not start a game in an existing room, and it
  reads `roomId` / `players` from the request body (see `docs/gaas_integration.md`).
- **DELETE /api/v1/games/:id**: End a game

> 放置、分割等對局操作只走 WebSocket（`GameChannel` 的 `place_stack`／`split_stack`，見 `docs/realtime_channels.md`）。
> 原本的 HTTP 操作端點（`place-stack`、`split-stack`、`*-automatically`、`init-map-automatically`、`reset-game`）
> 已於 2026-12-13 移除（migration-plan D-2）。

### Bot Management

- **GET /api/v1/bots**: List all bots
- **POST /api/v1/bots**: Create a new bot
- **GET /api/v1/bots/:id**: Get details of a specific bot
- **PUT /api/v1/bots/:id**: Update a bot
- **DELETE /api/v1/bots/:id**: Delete a bot

The API follows RESTful principles and is organized around the main resources of the application: users, rooms, games, and bots. The endpoints provide the necessary operations to manage these resources and interact with the game system.
