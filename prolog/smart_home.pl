:- module(smart_home, [
    reset_state/0, ensure_state/0,
    room/1, rooms/1, room_label/2,
    current_light/2, current_brightness/2,
    motion_detected/2, room_occupancy/2,
    current_time_mode/1, current_smart_mode/1,
    valid_status/1, valid_brightness/1,
    valid_motion/1, valid_occupancy/1, valid_time_mode/1,
    turn_on_room/1, turn_off_room/1, set_brightness/2,
    all_lights_on/0, all_lights_off/0,
    set_motion/2, set_occupancy/2, room_active/1,
    set_time_mode/1, apply_automatic_lighting/0,
    apply_energy_saving/1, apply_energy_saving_all/0,
    apply_smart_mode/1, smart_mode_name/1, smart_mode_label/2,
    solve/2, solve/3, solve_for_goal/3, goal_state/1,
    current_planning_state/1, plan_from_current/1,
    plan_from_current_to_goal/2, plan_and_apply_from_current/1, plan_text/2,
    last_action_log/1, get_last_action/1, set_last_action/1,
    last_plan_result/1, get_last_plan_result/1, set_last_plan_result/1,
    system_state_dict/1,
    test1/1, test2/1, test3/1, run_tests/0, run_all_tests/0
]).

:- use_module(library(lists)).

% Part 1. Rooms and initial state

% Room, label, default light status, brightness, and occupancy.
room_defaults(living_room, 'Living Room', off, 0, empty).
room_defaults(bedroom, 'Bedroom', on, 70, occupied).
room_defaults(kitchen, 'Kitchen', off, 0, empty).
room_defaults(bathroom, 'Bathroom', off, 0, empty).

room(Room) :-
    room_defaults(Room, _, _, _, _).

rooms(Rooms) :-
    findall(Room, room(Room), Rooms).

room_label(Room, Label) :-
    room_defaults(Room, Label, _, _, _).

:- dynamic current_light/2.      % current_light(Room, on/off)
:- dynamic current_brightness/2. % current_brightness(Room, 0-100)
:- dynamic motion_detected/2.    % motion_detected(Room, yes/no)
:- dynamic room_occupancy/2.     % room_occupancy(Room, occupied/empty)
:- dynamic current_time_mode/1.  % current_time_mode(day/night)
:- dynamic current_smart_mode/1. % current_smart_mode(Mode)
:- dynamic last_action_log/1.    % last_action_log(Text)
:- dynamic last_plan_result/1.   % last_plan_result(Text)
:- dynamic action_history/2.     % action_history(Timestamp, Text)

reset_state :-
    clear_state,
    forall(room_defaults(Room, _, Status, Brightness, Occupancy),
           reset_room(Room, Status, Brightness, Occupancy)),
    assertz(current_time_mode(day)),
    assertz(current_smart_mode(none)),
    assertz(last_plan_result('No plan generated yet.')),
    set_last_action('System reset to default state.').

reset_room(Room, Status, Brightness, Occupancy) :-
    assertz(current_light(Room, Status)),
    assertz(current_brightness(Room, Brightness)),
    assertz(motion_detected(Room, no)),
    assertz(room_occupancy(Room, Occupancy)).

clear_state :-
    retractall(current_light(_, _)),
    retractall(current_brightness(_, _)),
    retractall(motion_detected(_, _)),
    retractall(room_occupancy(_, _)),
    retractall(current_time_mode(_)),
    retractall(current_smart_mode(_)),
    retractall(last_action_log(_)),
    retractall(last_plan_result(_)),
    retractall(action_history(_, _)).

ensure_state :-
    (current_light(_, _) -> true ; reset_state).

% Part 2. Validation and lighting rules

valid_status(on).
valid_status(off).

valid_brightness(B) :-
    integer(B),
    B >= 0,
    B =< 100.

valid_motion(yes).
valid_motion(no).

valid_occupancy(occupied).
valid_occupancy(empty).

valid_time_mode(day).
valid_time_mode(night).

% A room is active when it is occupied OR motion is detected.
room_active(Room) :-
    room_occupancy(Room, occupied).
room_active(Room) :-
    motion_detected(Room, yes).

% A room should have light ON when active; otherwise OFF.
should_light_be(Room, on) :-
    room(Room),
    room_active(Room).
should_light_be(Room, off) :-
    room(Room),
    \+ room_active(Room).

count_lights(OnCount, OffCount) :-
    findall(R, (room(R), current_light(R, on)), OnRooms),
    findall(R, (room(R), current_light(R, off)), OffRooms),
    length(OnRooms, OnCount),
    length(OffRooms, OffCount).

average_brightness(Avg) :-
    rooms(Rooms),
    findall(B, (member(R, Rooms), current_brightness(R, B)), Bs),
    sum_list(Bs, Sum),
    length(Bs, N),
    (N =:= 0 -> Avg = 0 ; Avg is round(Sum / N)).

% Simple estimated energy metric for UI display (brightness sum of ON lights).
energy_estimate(Units, Percent) :-
    findall(B, (room(R), current_light(R, on), current_brightness(R, B)), Bs),
    sum_list(Bs, Units),
    rooms(Rooms),
    length(Rooms, N),
    Max is N * 100,
    (Max =:= 0 -> Percent = 0 ; Percent is round((Units / Max) * 100)).

% Part 3. Manual light and brightness control

default_on_brightness(_Room, 60) :-
    current_time_mode(day), !.
default_on_brightness(_Room, 40) :-
    current_time_mode(night).

% Core predicate: set a room light status and keep brightness consistent.
set_room_light(Room, Status) :-
    room(Room),
    valid_status(Status),
    retractall(current_light(Room, _)),
    assertz(current_light(Room, Status)),
    adjust_brightness_for_status(Room, Status).

adjust_brightness_for_status(Room, off) :-
    retractall(current_brightness(Room, _)),
    assertz(current_brightness(Room, 0)).
adjust_brightness_for_status(Room, on) :-
    (   current_brightness(Room, B), B > 0
    ->  true
    ;   retractall(current_brightness(Room, _)),
        default_on_brightness(Room, DefaultB),
        assertz(current_brightness(Room, DefaultB))
    ).

turn_on_room(Room) :- set_room_power(Room, on, 'ON').
turn_off_room(Room) :- set_room_power(Room, off, 'OFF').

set_room_power(Room, Status, StatusText) :-
    set_room_light(Room, Status),
    room_label(Room, Label),
    format(atom(Msg), 'Turned ~w ~w.', [StatusText, Label]),
    set_last_action(Msg).

% Brightness control (0-100). Brightness 0 turns the light OFF.
set_brightness(Room, Brightness) :-
    room(Room),
    valid_brightness(Brightness),
    room_label(Room, Label),
    (   Brightness =:= 0
    ->  set_room_light(Room, off),
        format(atom(Msg), 'Set ~w brightness to 0%% (light turned OFF).', [Label])
    ;   set_light_at_brightness(Room, Brightness),
        format(atom(Msg), 'Set ~w brightness to ~w%%.', [Label, Brightness])
    ),
    set_last_action(Msg).

set_light_at_brightness(Room, Brightness) :-
    retractall(current_light(Room, _)),
    assertz(current_light(Room, on)),
    retractall(current_brightness(Room, _)),
    assertz(current_brightness(Room, Brightness)).

all_lights_on :-
    forall(room(Room), set_room_light(Room, on)),
    set_last_action('All lights turned ON.').

all_lights_off :-
    forall(room(Room), set_room_light(Room, off)),
    set_last_action('All lights turned OFF.').

% Part 4. Sensors and automatic lighting

% Update motion fact for a room.
set_motion(Room, Motion) :-
    room(Room),
    valid_motion(Motion),
    retractall(motion_detected(Room, _)),
    assertz(motion_detected(Room, Motion)).

% Update occupancy fact for a room.
set_occupancy(Room, Occupancy) :-
    room(Room),
    valid_occupancy(Occupancy),
    retractall(room_occupancy(Room, _)),
    assertz(room_occupancy(Room, Occupancy)).

% Apply automation rule to one room based on logical rules.
auto_light_room(Room) :-
    room(Room),
    (   should_light_be(Room, on)
    ->  set_room_light(Room, on),
        apply_energy_saving(Room)
    ;   set_room_light(Room, off)
    ).

% Apply automatic lighting to all rooms.
apply_automatic_lighting :-
    forall(room(Room), auto_light_room(Room)),
    set_last_action('Automatic lighting applied based on occupancy/motion.').

% Convenience predicate: record motion then apply automation for that room.
detect_motion(Room, Motion) :-
    set_motion(Room, Motion),
    (   Motion == yes
    ->  set_occupancy(Room, occupied)
    ;   true
    ),
    auto_light_room(Room),
    room_label(Room, Label),
    format(atom(Msg), 'Motion update for ~w: ~w (automation applied).', [Label, Motion]),
    set_last_action(Msg).

set_time_mode(Mode) :-
    valid_time_mode(Mode),
    retractall(current_time_mode(_)),
    assertz(current_time_mode(Mode)),
    format(atom(Msg), 'Time mode set to ~w.', [Mode]),
    set_last_action(Msg).

% Part 5. Energy saving and smart modes

smart_mode_name(Mode) :- smart_mode_label(Mode, _).

smart_mode_label(study, 'Study Mode').
smart_mode_label(sleep, 'Sleep Mode').
smart_mode_label(relax, 'Relax Mode').
smart_mode_label(away, 'Away Mode').
smart_mode_label(none, 'None').

% Turn off inactive rooms and cap brightness at night without logging each room.
apply_energy_saving(Room) :-
    \+ room_active(Room), !,
    set_room_light(Room, off).
apply_energy_saving(Room) :-
    current_time_mode(night),
    room_active(Room),
    current_brightness(Room, Brightness),
    Brightness > 50, !,
    set_light_at_brightness(Room, 50).
apply_energy_saving(_).

apply_energy_saving_all :-
    forall(room(Room), apply_energy_saving(Room)),
    set_last_action('Energy-saving rules applied.').

apply_smart_mode(Mode) :-
    smart_mode_name(Mode),
    retractall(current_smart_mode(_)),
    assertz(current_smart_mode(Mode)),
    apply_mode_profile(Mode),
    smart_mode_label(Mode, Label),
    format(atom(Msg), 'Smart mode applied: ~w.', [Label]),
    set_last_action(Msg).

% Brightness in the order returned by rooms/1. Zero means off and empty.
mode_brightness(study, [100, 80, 0, 0]).
mode_brightness(sleep, [0, 10, 0, 0]).
mode_brightness(relax, [50, 30, 0, 0]).

apply_mode_profile(Mode) :-
    mode_brightness(Mode, Levels),
    rooms(Rooms),
    maplist(apply_profile_light, Rooms, Levels),
    maplist(apply_profile_occupancy, Rooms, Levels).
apply_mode_profile(away) :-
    all_lights_off,
    forall(room(Room), set_occupancy(Room, empty)),
    forall(room(Room), set_motion(Room, no)).
apply_mode_profile(none).

apply_profile_light(Room, 0) :- set_room_light(Room, off).
apply_profile_light(Room, Level) :- Level > 0, set_brightness(Room, Level).

apply_profile_occupancy(Room, Level) :-
    (Level > 0 -> Occupancy = occupied ; Occupancy = empty),
    set_occupancy(Room, Occupancy).

% Part 6. Planning

goal_state([
    light_status(living_room, on),
    light_status(bedroom, off)
]).

possible_action(State, Action, NextState) :-
    action_for_goal(Room, After, Action),
    room(Room),
    opposite_status(After, Before),
    select(light_status(Room, Before), State,
           light_status(Room, After), NextState).

opposite_status(on, off).
opposite_status(off, on).

% Prefer actions that satisfy an unmet goal condition.
preferred_action(State, Goal, Action, NextState) :-
    unsatisfied_goal(State, Goal, light_status(Room, Desired)),
    action_for_goal(Room, Desired, Action),
    possible_action(State, Action, NextState).
preferred_action(State, Goal, Action, NextState) :-
    possible_action(State, Action, NextState),
    \+ (unsatisfied_goal(State, Goal, light_status(Room, Desired)),
        action_for_goal(Room, Desired, Action),
        possible_action(State, Action, _)).

unsatisfied_goal(State, Goal, light_status(Room, Desired)) :-
    member(light_status(Room, Desired), Goal),
    \+ member(light_status(Room, Desired), State).

action_for_goal(Room, on, turn_on_light(Room)).
action_for_goal(Room, off, turn_off_light(Room)).

goal_reached(_, []).
goal_reached(State, [light_status(Room, Status)|Rest]) :-
    member(light_status(Room, Status), State),
    goal_reached(State, Rest).

plan(State, Goal, _, []) :-
    goal_reached(State, Goal).
plan(State, Goal, Visited, [Action|Rest]) :-
    \+ goal_reached(State, Goal),
    preferred_action(State, Goal, Action, NextState),
    \+ member(NextState, Visited),
    plan(NextState, Goal, [NextState|Visited], Rest).

solve(InitialState, Plan) :-
    goal_state(Goal),
    solve_for_goal(InitialState, Goal, Plan).

solve_for_goal(InitialState, Goal, Plan) :-
    plan(InitialState, Goal, [InitialState], Plan).

solve(InitialState, Goal, Plan) :-
    solve_for_goal(InitialState, Goal, Plan).

% Shared dashboard formatting and regression tests.
:- include('../Prolog/dashboard_state.pl').
:- include('../Prolog/tests.pl').

:- initialization(ensure_state).
