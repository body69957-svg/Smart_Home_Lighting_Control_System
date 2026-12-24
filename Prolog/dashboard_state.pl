% Shared dashboard data, action history, and plan display.

status_text(on, 'ON').
status_text(off, 'OFF').

set_last_action(Msg) :-
    retractall(last_action_log(_)),
    assertz(last_action_log(Msg)),
    log_action(Msg).

log_action(Msg) :-
    get_time(TS),
    assertz(action_history(TS, Msg)).

get_last_action(Msg) :-
    ( last_action_log(Msg) -> true ; Msg = 'No actions yet.' ).

get_last_plan_result(Msg) :-
    ( last_plan_result(Msg) -> true ; Msg = 'No plan generated yet.' ).

set_last_plan_result(Msg) :-
    retractall(last_plan_result(_)),
    assertz(last_plan_result(Msg)).

% State export helpers (used by HTTP API).
room_status_dict(Room, Dict) :-
    room(Room),
    room_label(Room, Label),
    current_light(Room, Status),
    current_brightness(Room, B),
    motion_detected(Room, Motion),
    room_occupancy(Room, Occ),
    (room_active(Room) -> Active = true ; Active = false),
    Dict = _{
        id: Room,
        label: Label,
        status: Status,
        brightness: B,
        motion: Motion,
        occupancy: Occ,
        active: Active
    }.

all_rooms_status_list(RoomsList) :-
    rooms(Rooms),
    maplist(room_status_dict, Rooms, RoomsList).

history_list(Limit, Items) :-
    findall(TS-Msg, action_history(TS, Msg), Pairs),
    sort(1, @>=, Pairs, SortedDesc),
    take_limit(SortedDesc, Limit, Limited),
    maplist(history_pair_dict, Limited, Items).

history_pair_dict(TS-Msg, _{timestamp: TS, message: Msg}).

take_limit(_, 0, []) :- !.
take_limit([], _, []) :- !.
take_limit([H|T], N, [H|Rest]) :-
    N > 0,
    N1 is N - 1,
    take_limit(T, N1, Rest).

% Planning-state text for UI/API display.
state_text(State, Text) :-
    maplist(state_item_text, State, Parts),
    atomic_list_concat(Parts, ', ', Text).

state_item_text(light_status(Room, Status), Text) :-
    room_label(Room, Label),
    status_text(Status, SText),
    format(atom(Text), '~w=~w', [Label, SText]).

% Full state dictionary for the GUI/API.
system_state_dict(State) :-
    ensure_state,
    all_rooms_status_list(RoomsList),
    count_lights(OnCount, OffCount),
    average_brightness(AvgB),
    current_time_mode(TimeMode),
    current_smart_mode(SmartMode),
    smart_mode_label(SmartMode, SmartModeLabel),
    get_last_action(LastAction),
    get_last_plan_result(LastPlan),
    current_planning_state(CurrentPlanState),
    goal_state(DefaultGoal),
    state_text(CurrentPlanState, CurrentPlanStateText),
    state_text(DefaultGoal, DefaultGoalText),
    history_list(12, History),
    energy_estimate(EnergyUnits, EnergyPercent),
    rooms(Rooms),
    length(Rooms, TotalRooms),
    State = _{
        rooms: RoomsList,
        summary: _{
            totalRooms: TotalRooms,
            lightsOn: OnCount,
            lightsOff: OffCount,
            averageBrightness: AvgB,
            timeMode: TimeMode,
            smartMode: SmartMode,
            smartModeLabel: SmartModeLabel,
            lastAction: LastAction
        },
        energy: _{
            activeLights: OnCount,
            estimatedUnits: EnergyUnits,
            estimatedPercentOfMax: EnergyPercent,
            note: 'Estimated value based on brightness sum (not a real power meter).'
        },
        planning: _{
            currentStateText: CurrentPlanStateText,
            defaultGoalText: DefaultGoalText,
            lastResult: LastPlan
        },
        history: History
    }.

current_planning_state(State) :-
    findall(light_status(Room, Status),
            (room(Room), current_light(Room, Status)),
            StateUnsorted),
    sort(StateUnsorted, State).

plan_from_current(Plan) :-
    current_planning_state(State),
    solve(State, Plan).

plan_from_current_to_goal(Goal, Plan) :-
    current_planning_state(State),
    solve_for_goal(State, Goal, Plan).

% Apply planned actions to the real system state.
apply_planned_action(turn_on_light(Room)) :-
    set_room_light(Room, on).
apply_planned_action(turn_off_light(Room)) :-
    set_room_light(Room, off).

apply_plan_to_system([]).
apply_plan_to_system([Action|Rest]) :-
    apply_planned_action(Action),
    apply_plan_to_system(Rest).

plan_and_apply_from_current(Plan) :-
    plan_from_current(Plan),
    apply_plan_to_system(Plan),
    plan_text(Plan, Text),
    format(atom(Msg), 'Plan generated and applied: ~w', [Text]),
    set_last_action(Msg),
    set_last_plan_result(Msg).

% Plan text formatting (used by CLI/API/GUI display).
plan_text([], 'No actions needed. Goal already satisfied.').
plan_text(Plan, Text) :-
    Plan \= [],
    plan_text_steps(Plan, 1, Parts),
    atomic_list_concat(Parts, ' | ', Text).

plan_text_steps([], _, []).
plan_text_steps([Action|Rest], N, [Part|Parts]) :-
    action_text(Action, AText),
    format(atom(Part), '~w. ~w', [N, AText]),
    N1 is N + 1,
    plan_text_steps(Rest, N1, Parts).

action_text(turn_on_light(Room), Text) :-
    room_label(Room, Label),
    format(atom(Text), 'Turn ON ~w', [Label]).
action_text(turn_off_light(Room), Text) :-
    room_label(Room, Label),
    format(atom(Text), 'Turn OFF ~w', [Label]).
