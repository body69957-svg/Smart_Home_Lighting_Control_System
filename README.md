# LumaHome — Smart Home Lighting Control System

A fully separated **Prolog backend + GUI frontend** web application for smart home lighting control.

SWI-Prolog remains the real decision-making engine. The GUI only renders state and sends user actions to the HTTP API; all lighting rules, automation, energy saving, and planning are computed in Prolog.

## Architecture

```text
Smart_Home_Lighting_Control_System/
├── Prolog/                         # Backend (logic + HTTP API)
│   ├── dashboard_state.pl          # Shared dashboard data, action history, and plan display
│   ├── tests.pl                    # Shared regression tests and test1/2/3
│   ├── main.pl                     # Prolog entry point for the server
│   ├── smart_home.pl               # Compatibility entry point used by this server
│   └── server.pl                   # SWI-Prolog HTTP server + JSON API + static GUI serving
├── GUI/                            # Frontend (presentation only)
│   ├── index.html                  # Dashboard markup
│   ├── css/style.css               # Dashboard styling
│   ├── js/app.js                   # UI rendering + fetch() API client
│   └── assets/                     # Frontend assets (icons/images/.gitkeep)
├── run.sh                          # Launcher: starts server on port 8080
├── prolog/smart_home.pl             # Main Prolog file with six sections
├── README.md                       # This documentation
├── smart_home_lighting.pl          # Compatibility wrapper to the new Prolog/ modules
├── smart_home_lighting_backup.pl   # Original project backup (preserved)
└── backup_original/                # Original source backup (preserved)
```

### Separation of concerns

- `prolog/smart_home.pl` contains the six core sections for the project team.
- `Prolog/server.pl` imports `smart_home.pl`, exposes JSON endpoints, and serves static files from `../GUI`.
- `GUI/js/app.js` contains no smart-home decisions. It sends requests and renders the state returned by Prolog.

## How frontend and backend communicate

1. `run.sh` starts `Prolog/server.pl` with SWI-Prolog on port `8080`.
2. The server serves `GUI/index.html` at `http://localhost:8080/`.
3. `GUI/js/app.js` calls JSON endpoints under `/api/` with `fetch()`.
4. Each endpoint runs predicates from `prolog/smart_home.pl`.
5. The server returns the updated system state (`smart_home:system_state_dict/1`) as JSON.
6. The GUI re-renders from that returned state. No fake or hardcoded frontend data is used.

Because the GUI and API use same-origin relative URLs (`/api/...`), there are no CORS errors when the app is opened via `http://localhost:8080`.

## API endpoints

| Method | Endpoint | Purpose |
|---|---|---|
| `GET` | `/api/state` | Full current Prolog state |
| `POST` | `/api/room/action` | Turn a room ON/OFF |
| `POST` | `/api/room/brightness` | Set brightness (0–100) |
| `POST` | `/api/room/motion` | Set motion fact |
| `POST` | `/api/room/occupancy` | Set occupancy fact |
| `POST` | `/api/all` | Turn all lights ON/OFF |
| `POST` | `/api/automation/apply` | Apply automatic lighting rules |
| `POST` | `/api/energy/apply` | Apply energy-saving rules |
| `POST` | `/api/time_mode` | Set day/night mode |
| `POST` | `/api/mode` | Apply smart mode (study/sleep/relax/away/none) |
| `GET` | `/api/plan/default` | Generate default plan from current state |
| `POST` | `/api/plan/apply` | Generate and apply default plan |
| `POST` | `/api/plan/custom` | Generate plan for custom goal |
| `POST` | `/api/reset` | Reset to default Prolog state |
| `GET` | `/api/health` | Health check |

Example:

```bash
curl -s http://localhost:8080/api/health
curl -s http://localhost:8080/api/state
curl -s -X POST http://localhost:8080/api/room/action \
  -H 'Content-Type: application/json' \
  -d '{"room":"living_room","action":"on"}'
```

## Prolog team walkthrough

The six numbered sections in [prolog/smart_home.pl](prolog/smart_home.pl) follow the presentation order below. From the project root, start SWI-Prolog with `swipl -q -s prolog/smart_home.pl` and run each example at the `?-` prompt.

| Student | Section | Example query | Expected result |
| --- | --- | --- | --- |
| 1 | Rooms and initial state | `reset_state, rooms(Rooms).` | `Rooms = [living_room, bedroom, kitchen, bathroom]` |
| 2 | Validation and lighting rules | `reset_state, valid_brightness(70), room_active(Room).` | `Room = bedroom` |
| 3 | Manual light and brightness control | `reset_state, turn_on_room(kitchen), set_brightness(kitchen, 45), current_brightness(kitchen, B).` | `B = 45` |
| 4 | Sensors and automatic lighting | `reset_state, set_motion(bathroom, yes), apply_automatic_lighting, current_light(bathroom, Status).` | `Status = on` |
| 5 | Energy saving and smart modes | `reset_state, apply_smart_mode(study), set_time_mode(night), apply_energy_saving_all, current_brightness(living_room, B).` | `B = 50` |
| 6 | Planning | `reset_state, plan_from_current(Plan).` | `Plan = [turn_on_light(living_room), turn_off_light(bedroom)]` |

## Requirements

- Ubuntu/Linux with **SWI-Prolog** (`swipl`)
- A modern browser (Chrome, Firefox, Edge, etc.)
- No npm, Node.js, or Python runtime is required

Install SWI-Prolog:

```bash
sudo apt update
sudo apt install swi-prolog
```

Check installation:

```bash
swipl --version
```

## Run the application

From the project root:

```bash
./run.sh
```

Then open:

```text
http://localhost:8080
```

Stop the server with `Ctrl+C`.

To use a different port:

```bash
PORT=8081 ./run.sh
```

Then open `http://localhost:8081`.

## Test the Prolog logic independently

### Quick tests

```bash
swipl -q -s prolog/smart_home.pl -g "run_all_tests, halt."
```

### Original planning queries

```prolog
?- test1(Plan).
?- test2(Plan).
?- test3(Plan).
?- solve([
     light_status(living_room, off),
     light_status(bedroom, on),
     light_status(kitchen, off),
     light_status(bathroom, off)
   ], Plan).
```

Expected: each query produces a valid action plan to the default goal (`living_room = ON`, `bedroom = OFF`).

