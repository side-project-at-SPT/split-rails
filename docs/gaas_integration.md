# gaas integration

## Overview

## First page

the iframe window open

### request

```
GET 'https://split-sheep-spt.zeabur.app/#/games/${GAME_ID}?token=${PLAYER_JWT}'
```

### TODO

1. Ask backend to verify the token
2. The current process is, post https://spt-games-split.zeabur.app/api/v1/users/login-via-gaas-token to exchange the ++token++ for a jwt
3. In the future, we should be able to play game with auth0 token directly

#### request

```
POST 'https://spt-games-split.zeabur.app/api/v1/users/login-via-gaas-token'
Headers: 'Authorization: Bearer ${token}'
```

#### response

```json
{
  "token": "jwt to play the game"
}
```

## End of the game

Once the game is over, frontend can close the room. Closing the room also notifies
GaaS that the game has ended.

> **NOTE:** This used to be `POST /api/v1/games/:id/end-game-via-gaas-token`.
> That action was removed in `15b05f1` and the logic moved into the room-close
> flow (`Domain::SplitRoom::Command::Close` -> `Room#call_gaas_end_game`),
> but the route and this document were not updated at the time. The old
> endpoint has never worked since then.

### request

```
POST 'https://spt-games-split.zeabur.app/api/v1/rooms/${ROOM_ID}/close'
Headers: 'Authorization: Bearer ${TOKEN_FROM_GAAS}'
```

The backend resolves the GaaS room id from redis (`gaas_room_id_of:<room_id>`)
and calls `POST https://api.gaas.waterballsa.tw/rooms/:room_id:endGame` with the
GaaS token. If the caller is not a GaaS player, a token stored at join time is
used instead (`room:<room_id>:gaas_tokens`).

### response

```json
// 200 — empty body
// 401  { "error": "User not found" }
// 403  { "error": "You are not the owner of this room" }
// 404  { "error": "Room not found" }
```
