/*
  Smart Home Lighting Control System
  Logic Programming Project - SWI-Prolog

  This upgraded version preserves the original planning logic (solve/3 style,
  test1/2/3) and adds:
  - Individual room ON/OFF control
  - Brightness levels (0-100)
  - All lights ON/OFF
  - Motion detection facts
  - Automatic lighting based on occupancy
  - Day/Night modes
  - Energy-saving rules
  - Smart modes: Study, Sleep, Relax, Away
  - Planning algorithm (initial state -> goal state -> action sequence)
  - HTTP server with pure HTML forms (no CSS, no JavaScript)

  Run:
    swipl -s smart_home_lighting.pl -g start_server
  Then open:
    http://localhost:8080
*/

:- module(smart_home_lighting, [
    start_server/0,
    start_server/1,
    stop_server/0,
    reset_state/0,
    solve/2,
    test1/1,
    test2/1,
    test3/1,
    run_tests/0,
    run_all_tests/0,
    start_gui/0
]).

:- use_module(library(http/thread_httpd)).
:- use_module(library(http/http_dispatch)).
:- use_module(library(http/http_parameters)).
:- use_module(library(http/html_write)).
:- use_module(library(lists)).
:- use_module(library(clpfd)).

/* ============================================================
   1. ROOMS AND BASIC FACTS
   ============================================================ */

% The four rooms required by the project.
room(living_room).
room(bedroom).
room(kitchen).
room(bathroom).

rooms([living_room, bedroom, kitchen, bathroom]).

% Human-readable room names for the HTML interface.
room_label(living_room, 'Living Room').
room_label(bedroom, 'Bedroom').
room_label(kitchen, 'Kitchen').
room_label(bathroom, 'Bathroom').

% Valid smart modes.
smart_mode_name(study).
smart_mode_name(sleep).
smart_mode_name(relax).
smart_mode_name(away).
smart_mode_name(none).

smart_mode_label(study, 'Study Mode').
smart_mode_label(sleep, 'Sleep Mode').
smart_mode_label(relax, 'Relax Mode').
smart_mode_label(away, 'Away Mode').
smart_mode_label(none, 'None').

/* ============================================================
   2. DYNAMIC STATE (current system state)
   These facts represent the real-time state used by the web UI.
   ============================================================ */

:- dynamic current_light/2.      % current_light(Room, on/off)
:- dynamic current_brightness/2. % current_brightness(Room, 0-100)
:- dynamic motion_detected/2.    % motion_detected(Room, yes/no)
:- dynamic room_occupancy/2.     % room_occupancy(Room, occupied/empty)
:- dynamic current_time_mode/1.  % current_time_mode(day/night)
:- dynamic current_smart_mode/1. % current_smart_mode(Mode)
:- dynamic last_action_log/1.    % last_action_log(Text)
:- dynamic last_plan_result/1.   % last_plan_result(Text)

/* ============================================================
   3. STATE INITIALIZATION / RESET
   ============================================================ */

% Clear all dynamic state facts.
clear_state :-
    retractall(current_light(_, _)),
    retractall(current_brightness(_, _)),
    retractall(motion_detected(_, _)),
    retractall(room_occupancy(_, _)),
    retractall(current_time_mode(_)),
    retractall(current_smart_mode(_)),
    retractall(last_action_log(_)),
    retractall(last_plan_result(_)).

% Default initial state (also matches the original project's spirit).
% Living room off, bedroom on, kitchen off, bathroom off.
reset_state :-
    clear_state,
    assertz(current_light(living_room, off)),
    assertz(current_light(bedroom, on)),
    assertz(current_light(kitchen, off)),
    assertz(current_light(bathroom, off)),
    assertz(current_brightness(living_room, 0)),
    assertz(current_brightness(bedroom, 70)),
    assertz(current_brightness(kitchen, 0)),
    assertz(current_brightness(bathroom, 0)),
    assertz(motion_detected(living_room, no)),
    assertz(motion_detected(bedroom, no)),
    assertz(motion_detected(kitchen, no)),
    assertz(motion_detected(bathroom, no)),
    assertz(room_occupancy(living_room, empty)),
    assertz(room_occupancy(bedroom, occupied)),
    assertz(room_occupancy(kitchen, empty)),
    assertz(room_occupancy(bathroom, empty)),
    assertz(current_time_mode(day)),
    assertz(current_smart_mode(none)),
    assertz(last_action_log('System reset to default state.')),
    assertz(last_plan_result('No plan generated yet.')).

% Ensure state exists when server starts.
ensure_state :-
    ( current_light(_, _) -> true ; reset_state ).

/* ============================================================
   4. STATE HELPERS / VALIDATION
   ============================================================ */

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

% Safe conversion from atom/string to integer brightness.
parse_brightness(ValueAtom, Brightness) :-
    (   atom(ValueAtom)
    ->  atom_number(ValueAtom, Number)
    ;   number(ValueAtom)
    ->  Number = ValueAtom
    ;   fail
    ),
    Brightness is round(Number),
    valid_brightness(Brightness).

% Clamp-like safe setter: invalid brightness fails.
brightness_or_default(off, _, 0).
brightness_or_default(on, B, B) :- valid_brightness(B), B > 0.
brightness_or_default(on, B, 100) :- valid_brightness(B), B =:= 0.

/* ============================================================
   5. CORE LIGHT CONTROL PREDICATES
   ============================================================ */

% Set a room light on/off. Also adjusts brightness logically.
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

% Default brightness depends on time mode (energy-saving aware).
default_on_brightness(_Room, 60) :-
    current_time_mode(day), !.
default_on_brightness(_Room, 40) :-
    current_time_mode(night).

% Turn one room on.
turn_on_room(Room) :-
    set_room_light(Room, on),
    room_label(Room, Label),
    format(atom(Msg), 'Turned ON ~w.', [Label]),
    set_last_action(Msg).

% Turn one room off.
turn_off_room(Room) :-
    set_room_light(Room, off),
    room_label(Room, Label),
    format(atom(Msg), 'Turned OFF ~w.', [Label]),
    set_last_action(Msg).

% Set brightness for a room. Brightness 0 turns light off; >0 turns it on.
set_brightness(Room, Brightness) :-
    room(Room),
    valid_brightness(Brightness),
    (   Brightness =:= 0
    ->  set_room_light(Room, off),
        room_label(Room, Label),
        format(atom(Msg), 'Set ~w brightness to 0%% (light turned OFF).', [Label])
    ;   retractall(current_light(Room, _)),
        assertz(current_light(Room, on)),
        retractall(current_brightness(Room, _)),
        assertz(current_brightness(Room, Brightness)),
        room_label(Room, Label),
        format(atom(Msg), 'Set ~w brightness to ~w%%.', [Label, Brightness])
    ),
    set_last_action(Msg).

% All lights ON.
all_lights_on :-
    forall(room(Room), set_room_light(Room, on)),
    set_last_action('All lights turned ON.').

% All lights OFF.
all_lights_off :-
    forall(room(Room), set_room_light(Room, off)),
    set_last_action('All lights turned OFF.').

/* ============================================================
   6. MOTION / OCCUPANCY / TIME MODE FACTS & RULES
   ============================================================ */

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

% A room is considered active when occupied or motion is detected.
room_active(Room) :-
    room_occupancy(Room, occupied).
room_active(Room) :-
    motion_detected(Room, yes).

% Day/Night mode control.
set_time_mode(Mode) :-
    valid_time_mode(Mode),
    retractall(current_time_mode(_)),
    assertz(current_time_mode(Mode)),
    format(atom(Msg), 'Time mode set to ~w.', [Mode]),
    set_last_action(Msg).

/* ============================================================
   7. AUTOMATIC LIGHTING (based on occupancy/motion)
   ============================================================ */

% Apply automatic lighting to one room.
auto_light_room(Room) :-
    room(Room),
    (   room_active(Room)
    ->  set_room_light(Room, on),
        apply_energy_saving(Room)
    ;   set_room_light(Room, off)
    ).

% Apply automatic lighting to all rooms.
apply_automatic_lighting :-
    forall(room(Room), auto_light_room(Room)),
    set_last_action('Automatic lighting applied based on occupancy/motion.').

% Recommended brightness based on mode and room.
recommended_brightness(_, _, away, 0) :- !.
recommended_brightness(_, _, sleep, 10) :- !.
recommended_brightness(bedroom, _, relax, 30) :- !.
recommended_brightness(living_room, _, relax, 50) :- !.
recommended_brightness(_, _, relax, 35) :- !.
recommended_brightness(Room, _, study, 90) :-
    study_room(Room), !.
recommended_brightness(_, _, study, 40) :- !.
recommended_brightness(_, night, none, 40) :- !.
recommended_brightness(_, day, none, 70) :- !.
recommended_brightness(_, _, _, 60).

study_room(living_room).
study_room(bedroom).

/* ============================================================
   8. ENERGY-SAVING RULES
   ============================================================ */

% Energy saving rule:
% - If room is empty and no motion, light should be off.
% - If it's night and room is active, cap brightness to 50%.
% - In away mode, everything should be off.
energy_saving_action(Room, turn_off) :-
    \+ room_active(Room), !.
energy_saving_action(Room, cap_50) :-
    current_time_mode(night),
    room_active(Room),
    current_brightness(Room, B),
    B > 50, !.
energy_saving_action(_, keep).

apply_energy_saving(Room) :-
    energy_saving_action(Room, Action),
    perform_energy_action(Room, Action).

perform_energy_action(Room, turn_off) :-
    set_room_light(Room, off).
perform_energy_action(Room, cap_50) :-
    retractall(current_brightness(Room, _)),
    assertz(current_brightness(Room, 50)),
    retractall(current_light(Room, _)),
    assertz(current_light(Room, on)).
perform_energy_action(_Room, keep) :-
    true.

% Apply energy-saving rules across all rooms.
apply_energy_saving_all :-
    forall(room(Room), apply_energy_saving(Room)),
    set_last_action('Energy-saving rules applied.').

/* ============================================================
   9. SMART MODES
   ============================================================ */

% Apply a smart mode by updating mode fact and setting room states.
apply_smart_mode(Mode) :-
    smart_mode_name(Mode),
    retractall(current_smart_mode(_)),
    assertz(current_smart_mode(Mode)),
    apply_mode_profile(Mode),
    smart_mode_label(Mode, Label),
    format(atom(Msg), 'Smart mode applied: ~w.', [Label]),
    set_last_action(Msg).

% Mode profiles (logical rules for each mode).
apply_mode_profile(study) :-
    % Bright light for study in living room, moderate in bedroom, others off.
    set_room_light(living_room, on), set_brightness(living_room, 100),
    set_room_light(bedroom, on),     set_brightness(bedroom, 80),
    set_room_light(kitchen, off),
    set_room_light(bathroom, off),
    set_occupancy(living_room, occupied),
    set_occupancy(bedroom, occupied),
    set_occupancy(kitchen, empty),
    set_occupancy(bathroom, empty).

apply_mode_profile(sleep) :-
    % Bedroom dim, all others off.
    set_room_light(living_room, off),
    set_room_light(bedroom, on), set_brightness(bedroom, 10),
    set_room_light(kitchen, off),
    set_room_light(bathroom, off),
    set_occupancy(living_room, empty),
    set_occupancy(bedroom, occupied),
    set_occupancy(kitchen, empty),
    set_occupancy(bathroom, empty).

apply_mode_profile(relax) :-
    % Warm/moderate living room, dim bedroom, others off.
    set_room_light(living_room, on), set_brightness(living_room, 50),
    set_room_light(bedroom, on),     set_brightness(bedroom, 30),
    set_room_light(kitchen, off),
    set_room_light(bathroom, off),
    set_occupancy(living_room, occupied),
    set_occupancy(bedroom, occupied),
    set_occupancy(kitchen, empty),
    set_occupancy(bathroom, empty).

apply_mode_profile(away) :-
    % Everything off for safety/energy saving.
    all_lights_off,
    forall(room(R), set_occupancy(R, empty)),
    forall(room(R), set_motion(R, no)).

apply_mode_profile(none) :-
    % No forced profile; keep current state.
    true.

/* ============================================================
   10. PLANNING ALGORITHM (preserved & extended)
   Original project: goal is living room ON and bedroom OFF.
   We keep that and also support custom goals.
   ============================================================ */

% --- Original-style state representation for planning (as in project) ---
% planning uses light_status(Room, Status) facts inside a state list.

% Default initial and goal (kept from original project).
initial_state([
    light_status(living_room, off),
    light_status(bedroom, on),
    light_status(kitchen, off),
    light_status(bathroom, off)
]).

goal_state([
    light_status(living_room, on),
    light_status(bedroom, off)
]).

% An action changes the status of exactly one room.
possible_action(State, turn_on_light(Room), NextState) :-
    room(Room),
    select(light_status(Room, off), State,
           light_status(Room, on), NextState).

possible_action(State, turn_off_light(Room), NextState) :-
    room(Room),
    select(light_status(Room, on), State,
           light_status(Room, off), NextState).

% Goal-directed action selection:
% Prefer actions that directly satisfy an unsatisfied goal condition.
preferred_action(State, Goal, Action, NextState) :-
    unsatisfied_goal(State, Goal, light_status(Room, Desired)),
    action_for_goal(Room, Desired, Action),
    possible_action(State, Action, NextState).

preferred_action(State, Goal, Action, NextState) :-
    % Fallback: any valid action (keeps planner complete).
    possible_action(State, Action, NextState),
    \+ (unsatisfied_goal(State, Goal, light_status(Room, Desired)),
        action_for_goal(Room, Desired, Action),
        possible_action(State, Action, _)).

unsatisfied_goal(State, Goal, light_status(Room, Desired)) :-
    member(light_status(Room, Desired), Goal),
    \+ member(light_status(Room, Desired), State).

action_for_goal(Room, on, turn_on_light(Room)).
action_for_goal(Room, off, turn_off_light(Room)).

% A goal is reached when every required room status matches.
goal_reached(_, []).
goal_reached(State, [light_status(Room, Status)|Rest]) :-
    member(light_status(Room, Status), State),
    goal_reached(State, Rest).

% Planning: choose an action that moves toward the goal.
% The visited-state check prevents repeated states (avoids cycles).
% preferred_action/4 tries goal-relevant actions first, then falls back.
plan(State, Goal, _, []) :-
    goal_reached(State, Goal).

plan(State, Goal, Visited, [Action|Rest]) :-
    \+ goal_reached(State, Goal),
    preferred_action(State, Goal, Action, NextState),
    \+ member(NextState, Visited),
    plan(NextState, Goal, [NextState|Visited], Rest).

% Solve from a given initial state to the default goal.
solve(InitialState, Plan) :-
    goal_state(Goal),
    plan(InitialState, Goal, [InitialState], Plan).

% Solve with explicit goal (extension).
solve_for_goal(InitialState, Goal, Plan) :-
    plan(InitialState, Goal, [InitialState], Plan).

% Build a planning state from the current dynamic system state.
current_planning_state(State) :-
    findall(light_status(Room, Status),
            (room(Room), current_light(Room, Status)),
            StateUnsorted),
    sort(StateUnsorted, State).

% Plan from current actual system state to the default goal.
plan_from_current(Plan) :-
    current_planning_state(State),
    solve(State, Plan).

% Plan from current actual system state to a custom goal.
plan_from_current_to_goal(Goal, Plan) :-
    current_planning_state(State),
    solve_for_goal(State, Goal, Plan).

% Apply a planning action to the real dynamic state.
apply_planned_action(turn_on_light(Room)) :-
    set_room_light(Room, on).
apply_planned_action(turn_off_light(Room)) :-
    set_room_light(Room, off).

% Execute a full plan on the real system state.
apply_plan_to_system([]).
apply_plan_to_system([Action|Rest]) :-
    apply_planned_action(Action),
    apply_plan_to_system(Rest).

% Convenience: generate and apply plan from current state to default goal.
plan_and_apply_from_current(Plan) :-
    plan_from_current(Plan),
    apply_plan_to_system(Plan),
    plan_text(Plan, Text),
    format(atom(Msg), 'Plan generated and applied: ~w', [Text]),
    set_last_action(Msg),
    set_last_plan_result(Msg).

/* ============================================================
   11. ORIGINAL TEST QUERIES (preserved)
   ============================================================ */

test1(Plan) :-
    solve([
        light_status(living_room, off),
        light_status(bedroom, on),
        light_status(kitchen, off),
        light_status(bathroom, off)
    ], Plan).

test2(Plan) :-
    solve([
        light_status(living_room, off),
        light_status(bedroom, off),
        light_status(kitchen, on),
        light_status(bathroom, off)
    ], Plan).

test3(Plan) :-
    solve([
        light_status(living_room, on),
        light_status(bedroom, on),
        light_status(kitchen, on),
        light_status(bathroom, on)
    ], Plan).

/* ============================================================
   12. DISPLAY / LOGGING HELPERS
   ============================================================ */

set_last_action(Msg) :-
    retractall(last_action_log(_)),
    assertz(last_action_log(Msg)).

set_last_plan_result(Msg) :-
    retractall(last_plan_result(_)),
    assertz(last_plan_result(Msg)).

get_last_action(Msg) :-
    ( last_action_log(Msg) -> true ; Msg = 'No actions yet.' ).

get_last_plan_result(Msg) :-
    ( last_plan_result(Msg) -> true ; Msg = 'No plan generated yet.' ).

% Convert a plan (list of actions) to readable text.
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

% State text helpers for HTML display.
status_text(on, 'ON').
status_text(off, 'OFF').

yes_no_text(yes, 'Yes').
yes_no_text(no, 'No').

occupancy_text(occupied, 'Occupied').
occupancy_text(empty, 'Empty').

time_mode_text(day, 'Day').
time_mode_text(night, 'Night').

/* ============================================================
   13. HTTP SERVER (SWI-Prolog)
   ============================================================ */

:- http_handler(root(.), home_page, []).
:- http_handler(root(action), handle_action, [method(post)]).
:- http_handler(root(set_brightness), handle_set_brightness, [method(post)]).
:- http_handler(root(set_motion), handle_set_motion, [method(post)]).
:- http_handler(root(set_occupancy), handle_set_occupancy, [method(post)]).
:- http_handler(root(set_time_mode), handle_set_time_mode, [method(post)]).
:- http_handler(root(apply_auto), handle_apply_auto, [method(post)]).
:- http_handler(root(apply_energy), handle_apply_energy, [method(post)]).
:- http_handler(root(apply_mode), handle_apply_mode, [method(post)]).
:- http_handler(root(plan_default), handle_plan_default, [method(post)]).
:- http_handler(root(plan_apply), handle_plan_apply, [method(post)]).
:- http_handler(root(plan_custom), handle_plan_custom, [method(post)]).
:- http_handler(root(reset), handle_reset, [method(post)]).
:- http_handler(root(all_on), handle_all_on, [method(post)]).
:- http_handler(root(all_off), handle_all_off, [method(post)]).

% Start server on default port 8080.
start_server :-
    start_server(8080).

start_server(Port) :-
    ensure_state,
    catch(http_stop_server(Port, []), _, true),
    http_server(http_dispatch, [port(Port)]),
    format('~nSmart Home Lighting Control System server started.~n'),
    format('Open in browser: http://localhost:~w~n', [Port]),
    format('Press Ctrl+C to stop the server.~n~n'),
    wait_forever.

% Keep process alive after starting server from -g start_server.
wait_forever :-
    repeat,
    sleep(3600),
    fail.

stop_server :-
    http_stop_server(8080, []).

% Redirect helper: respond with updated home page.
respond_home :-
    home_page(_Request).

/* ============================================================
   14. HTML PAGE (PURE HTML, NO CSS, NO JS)
   ============================================================ */

home_page(_Request) :-
    ensure_state,
    get_last_action(LastAction),
    get_last_plan_result(LastPlan),
    current_time_mode(TimeMode),
    current_smart_mode(SmartMode),
    current_planning_state(CurrentState),
    goal_state(DefaultGoal),
    state_text(CurrentState, CurrentStateText),
    state_text(DefaultGoal, DefaultGoalText),
    reply_html_page(
        [title('Smart Home Lighting Control System')],
        [
            h1('Smart Home Lighting Control System'),
            p('Logic Programming Project (SWI-Prolog) - Pure HTML Interface'),
            hr([]),

            h2('Current System State'),
            p(['Last action: ', b(LastAction)]),
            p(['Time mode: ', b(TimeMode), ' | Smart mode: ', b(SmartMode)]),
            p(['Planning note: Default goal is Living Room ON and Bedroom OFF.']),
            \rooms_table,
            hr([]),

            h2('Individual Room Controls (ON/OFF + Brightness)'),
            \room_controls,
            hr([]),

            h2('All Lights Controls'),
            form([action('/all_on'), method('POST')], [
                button([type(submit)], 'All Lights ON')
            ]),
            form([action('/all_off'), method('POST')], [
                button([type(submit)], 'All Lights OFF')
            ]),
            hr([]),

            h2('Motion Detection and Occupancy (Logical Facts)'),
            p('Set motion/occupancy facts. Then use Automatic Lighting to apply logic rules.'),
            \motion_occupancy_controls,
            form([action('/apply_auto'), method('POST')], [
                button([type(submit)], 'Apply Automatic Lighting (Based on Occupancy/Motion)')
            ]),
            hr([]),

            h2('Day / Night Mode and Energy Saving'),
            \time_mode_controls,
            form([action('/apply_energy'), method('POST')], [
                button([type(submit)], 'Apply Energy-Saving Rules Now')
            ]),
            p('Energy-saving rules: empty/no-motion rooms turn OFF; at night active rooms are capped to 50% brightness.'),
            hr([]),

            h2('Smart Modes'),
            \smart_mode_controls,
            hr([]),

            h2('Planning Algorithm'),
            p(['Current planning state: ', code(CurrentStateText)]),
            p(['Default goal state: ', code(DefaultGoalText)]),
            form([action('/plan_default'), method('POST')], [
                button([type(submit)], 'Generate Plan (Current State -> Default Goal)')
            ]),
            form([action('/plan_apply'), method('POST')], [
                button([type(submit)], 'Generate AND Apply Plan (to Default Goal)')
            ]),
            p(b('Planning result:')),
            pre(LastPlan),
            h3('Custom Goal Planning'),
            p('Choose a goal status for each room and generate a plan from the current state.'),
            \custom_goal_form,
            hr([]),

            h2('Reset / Testing'),
            form([action('/reset'), method('POST')], [
                button([type(submit)], 'Reset to Default State')
            ]),
            p('For SWI-Prolog test queries, run: test1(P), test2(P), test3(P).'),
            p('Server command: swipl -s smart_home_lighting.pl -g start_server')
        ]).

% Helper to render planning state as text inside HTML.
state_text(State, Text) :-
    maplist(state_item_text, State, Parts),
    atomic_list_concat(Parts, ', ', Text).

state_item_text(light_status(Room, Status), Text) :-
    room_label(Room, Label),
    status_text(Status, SText),
    format(atom(Text), '~w=~w', [Label, SText]).

/* ---------- Rooms status table ---------- */

rooms_table -->
    {
        rooms(Rooms)
    },
    html([
        table([border(1), cellpadding(4)], [
            tr([
                th('Room'),
                th('Light Status'),
                th('Brightness'),
                th('Motion'),
                th('Occupancy'),
                th('Active (Rule)')
            ]),
            \room_rows(Rooms)
        ])
    ]).

room_rows([]) --> [].
room_rows([Room|Rest]) -->
    {
        room_label(Room, Label),
        current_light(Room, Status),
        current_brightness(Room, B),
        motion_detected(Room, Motion),
        room_occupancy(Room, Occ),
        status_text(Status, SText),
        yes_no_text(Motion, MText),
        occupancy_text(Occ, OText),
        (room_active(Room) -> Active = 'Yes' ; Active = 'No'),
        format(atom(BText), '~w%', [B])
    },
    html(tr([
        td(Label),
        td(SText),
        td(BText),
        td(MText),
        td(OText),
        td(Active)
    ])),
    room_rows(Rest).

/* ---------- Individual room controls ---------- */

room_controls -->
    { rooms(Rooms) },
    html([
        table([border(1), cellpadding(4)], [
            tr([th('Room'), th('ON/OFF'), th('Set Brightness (0-100)')]),
            \room_control_rows(Rooms)
        ])
    ]).

room_control_rows([]) --> [].
room_control_rows([Room|Rest]) -->
    {
        room_label(Room, Label),
        current_brightness(Room, B)
    },
    html(tr([
        td(Label),
        td([
            form([action('/action'), method('POST'), style('display:inline')], [
                input([type(hidden), name(room), value(Room)]),
                input([type(hidden), name(op), value(on)]),
                button([type(submit)], 'ON')
            ]),
            ' ',
            form([action('/action'), method('POST'), style('display:inline')], [
                input([type(hidden), name(room), value(Room)]),
                input([type(hidden), name(op), value(off)]),
                button([type(submit)], 'OFF')
            ])
        ]),
        td([
            form([action('/set_brightness'), method('POST')], [
                input([type(hidden), name(room), value(Room)]),
                input([type(number), name(value), min('0'), max('100'), value(B)]),
                ' ',
                button([type(submit)], 'Set Brightness')
            ])
        ])
    ])),
    room_control_rows(Rest).

/* ---------- Motion / occupancy controls ---------- */

motion_occupancy_controls -->
    { rooms(Rooms) },
    html([
        table([border(1), cellpadding(4)], [
            tr([th('Room'), th('Motion Fact'), th('Occupancy Fact')]),
            \motion_rows(Rooms)
        ])
    ]).

motion_rows([]) --> [].
motion_rows([Room|Rest]) -->
    {
        room_label(Room, Label),
        motion_detected(Room, Motion),
        room_occupancy(Room, Occ)
    },
    html(tr([
        td(Label),
        td([
            form([action('/set_motion'), method('POST')], [
                input([type(hidden), name(room), value(Room)]),
                \select_motion(Motion),
                ' ',
                button([type(submit)], 'Set Motion')
            ])
        ]),
        td([
            form([action('/set_occupancy'), method('POST')], [
                input([type(hidden), name(room), value(Room)]),
                \select_occupancy(Occ),
                ' ',
                button([type(submit)], 'Set Occupancy')
            ])
        ])
    ])),
    motion_rows(Rest).

select_motion(Current) -->
    {
        (Current == yes -> YesSel = [selected(selected)] ; YesSel = []),
        (Current == no  -> NoSel = [selected(selected)] ; NoSel = [])
    },
    html(select([name(value)], [
        option([value(no)|NoSel], 'No'),
        option([value(yes)|YesSel], 'Yes')
    ])).

select_occupancy(Current) -->
    {
        (Current == occupied -> OccSel = [selected(selected)] ; OccSel = []),
        (Current == empty    -> EmpSel = [selected(selected)] ; EmpSel = [])
    },
    html(select([name(value)], [
        option([value(empty)|EmpSel], 'Empty'),
        option([value(occupied)|OccSel], 'Occupied')
    ])).

/* ---------- Time mode controls ---------- */

time_mode_controls -->
    { current_time_mode(Current) },
    html([
        form([action('/set_time_mode'), method('POST')], [
            label('Select time mode: '),
            \select_time_mode(Current),
            ' ',
            button([type(submit)], 'Set Time Mode')
        ])
    ]).

select_time_mode(Current) -->
    {
        (Current == day -> DaySel = [selected(selected)] ; DaySel = []),
        (Current == night -> NightSel = [selected(selected)] ; NightSel = [])
    },
    html(select([name(value)], [
        option([value(day)|DaySel], 'Day'),
        option([value(night)|NightSel], 'Night')
    ])).

/* ---------- Smart mode controls ---------- */

smart_mode_controls -->
    { current_smart_mode(Current) },
    html([
        form([action('/apply_mode'), method('POST')], [
            label('Select smart mode: '),
            \select_smart_mode(Current),
            ' ',
            button([type(submit)], 'Apply Smart Mode')
        ]),
        p('Modes: Study (bright work areas), Sleep (dim bedroom), Relax (moderate warm lighting), Away (all off).')
    ]).

select_smart_mode(Current) -->
    {
        mode_selected(study, Current, S1),
        mode_selected(sleep, Current, S2),
        mode_selected(relax, Current, S3),
        mode_selected(away, Current, S4),
        mode_selected(none, Current, S5)
    },
    html(select([name(mode)], [
        option([value(study)|S1], 'Study Mode'),
        option([value(sleep)|S2], 'Sleep Mode'),
        option([value(relax)|S3], 'Relax Mode'),
        option([value(away)|S4], 'Away Mode'),
        option([value(none)|S5], 'None')
    ])).

mode_selected(Mode, Current, [selected(selected)]) :- Mode == Current, !.
mode_selected(_, _, []).

/* ---------- Custom goal form ---------- */

custom_goal_form -->
    { rooms(Rooms) },
    html([
        form([action('/plan_custom'), method('POST')], [
            table([border(1), cellpadding(4)], [
                tr([th('Room'), th('Goal Status')]),
                \goal_rows(Rooms)
            ]),
            p(button([type(submit)], 'Generate Plan for Custom Goal'))
        ])
    ]).

goal_rows([]) --> [].
goal_rows([Room|Rest]) -->
    {
        room_label(Room, Label),
        % Default goal selection matches original project where relevant.
        (Room == living_room -> OnSel = [selected(selected)], OffSel = [] ;
         Room == bedroom     -> OnSel = [], OffSel = [selected(selected)] ;
         OnSel = [], OffSel = [selected(selected)])
    },
    html(tr([
        td(Label),
        td(select([name(Room)], [
            option([value(on)|OnSel], 'ON'),
            option([value(off)|OffSel], 'OFF')
        ]))
    ])),
    goal_rows(Rest).

/* ============================================================
   15. HTTP HANDLERS (form submissions -> Prolog predicates)
   ============================================================ */

handle_action(Request) :-
    (   catch((
            http_parameters(Request, [
                room(RoomAtom, [atom]),
                op(OpAtom, [atom])
            ]),
            room(RoomAtom),
            handle_room_action(RoomAtom, OpAtom)
        ), _Error, fail)
    ->  true
    ;   set_last_action('Invalid room action request.')
    ),
    respond_home.

handle_room_action(Room, on) :- !, turn_on_room(Room).
handle_room_action(Room, off) :- !, turn_off_room(Room).
handle_room_action(_, _) :-
    set_last_action('Invalid ON/OFF action.').

handle_set_brightness(Request) :-
    (   catch((
            http_parameters(Request, [
                room(RoomAtom, [atom]),
                value(ValueAtom, [atom])
            ]),
            room(RoomAtom),
            parse_brightness(ValueAtom, B),
            set_brightness(RoomAtom, B)
        ), _Error, fail)
    ->  true
    ;   set_last_action('Invalid brightness request. Use 0-100.')
    ),
    respond_home.

handle_set_motion(Request) :-
    (   catch((
            http_parameters(Request, [
                room(RoomAtom, [atom]),
                value(MotionAtom, [atom])
            ]),
            room(RoomAtom),
            valid_motion(MotionAtom),
            set_motion(RoomAtom, MotionAtom),
            room_label(RoomAtom, Label),
            format(atom(Msg), 'Motion for ~w set to ~w.', [Label, MotionAtom]),
            set_last_action(Msg)
        ), _Error, fail)
    ->  true
    ;   set_last_action('Invalid motion request.')
    ),
    respond_home.

handle_set_occupancy(Request) :-
    (   catch((
            http_parameters(Request, [
                room(RoomAtom, [atom]),
                value(OccAtom, [atom])
            ]),
            room(RoomAtom),
            valid_occupancy(OccAtom),
            set_occupancy(RoomAtom, OccAtom),
            room_label(RoomAtom, Label),
            format(atom(Msg), 'Occupancy for ~w set to ~w.', [Label, OccAtom]),
            set_last_action(Msg)
        ), _Error, fail)
    ->  true
    ;   set_last_action('Invalid occupancy request.')
    ),
    respond_home.

handle_set_time_mode(Request) :-
    (   catch((
            http_parameters(Request, [
                value(ModeAtom, [atom])
            ]),
            set_time_mode(ModeAtom)
        ), _Error, fail)
    ->  true
    ;   set_last_action('Invalid time mode request.')
    ),
    respond_home.

handle_apply_auto(_Request) :-
    catch(apply_automatic_lighting, _Error,
          set_last_action('Failed to apply automatic lighting.')),
    respond_home.

handle_apply_energy(_Request) :-
    catch(apply_energy_saving_all, _Error,
          set_last_action('Failed to apply energy-saving rules.')),
    respond_home.

handle_apply_mode(Request) :-
    (   catch((
            http_parameters(Request, [
                mode(ModeAtom, [atom])
            ]),
            apply_smart_mode(ModeAtom)
        ), _Error, fail)
    ->  true
    ;   set_last_action('Invalid smart mode request.')
    ),
    respond_home.

handle_plan_default(_Request) :-
    (   catch((
            plan_from_current(Plan),
            plan_text(Plan, Text),
            current_planning_state(State),
            goal_state(Goal),
            state_text(State, SText),
            state_text(Goal, GText),
            format(atom(Msg),
                   'PLAN (Current -> Default Goal)\nCurrent: ~w\nGoal:    ~w\nPlan:    ~w',
                   [SText, GText, Text]),
            set_last_plan_result(Msg),
            set_last_action('Generated plan from current state to default goal.')
        ), _Error, fail)
    ->  true
    ;   set_last_plan_result('No valid plan was found for the default goal.'),
        set_last_action('Planning failed for default goal.')
    ),
    respond_home.

handle_plan_apply(_Request) :-
    (   catch((
            plan_from_current(Plan),
            plan_text(Plan, Text),
            apply_plan_to_system(Plan),
            format(atom(Msg),
                   'PLAN GENERATED AND APPLIED\nPlan: ~w\nResult: Goal satisfied in current system state.',
                   [Text]),
            set_last_plan_result(Msg),
            set_last_action('Plan generated and applied to system.')
        ), _Error, fail)
    ->  true
    ;   set_last_plan_result('No valid plan was found. No changes applied.'),
        set_last_action('Planning/apply failed.')
    ),
    respond_home.

handle_plan_custom(Request) :-
    (   catch((
            http_parameters(Request, [
                living_room(LAtom, [atom]),
                bedroom(BAtom, [atom]),
                kitchen(KAtom, [atom]),
                bathroom(BaAtom, [atom])
            ]),
            maplist(valid_status, [LAtom, BAtom, KAtom, BaAtom]),
            Goal = [
                light_status(living_room, LAtom),
                light_status(bedroom, BAtom),
                light_status(kitchen, KAtom),
                light_status(bathroom, BaAtom)
            ],
            current_planning_state(State),
            (   solve_for_goal(State, Goal, Plan)
            ->  plan_text(Plan, Text),
                state_text(State, SText),
                state_text(Goal, GText),
                format(atom(Msg),
                       'CUSTOM PLAN (Current -> Custom Goal)\nCurrent: ~w\nGoal:    ~w\nPlan:    ~w',
                       [SText, GText, Text]),
                set_last_plan_result(Msg),
                set_last_action('Generated custom plan.')
            ;   set_last_plan_result('No valid plan was found for the custom goal.'),
                set_last_action('Custom planning failed.')
            )
        ), _Error, fail)
    ->  true
    ;   set_last_plan_result('Invalid custom goal request.'),
        set_last_action('Invalid custom goal request.')
    ),
    respond_home.

handle_all_on(_Request) :-
    catch(all_lights_on, _Error, set_last_action('Failed to turn all lights on.')),
    respond_home.

handle_all_off(_Request) :-
    catch(all_lights_off, _Error, set_last_action('Failed to turn all lights off.')),
    respond_home.

handle_reset(_Request) :-
    catch(reset_state, _Error, true),
    respond_home.

/* ============================================================
   16. TEST CASES (run in SWI-Prolog)
   Usage in swipl:
     ?- consult('smart_home_lighting.pl').
     ?- run_tests.
   ============================================================ */

% Helper to assert a condition with a label.
check_true(Label, Goal) :-
    (   call(Goal)
    ->  format('PASS: ~w~n', [Label])
    ;   format('FAIL: ~w~n', [Label]),
        throw(test_failed(Label))
    ).

% 1. Turning on a specific room.
test_turn_on_specific :-
    reset_state,
    turn_off_room(kitchen),
    turn_on_room(kitchen),
    check_true('Kitchen is ON after turn_on_room', current_light(kitchen, on)),
    check_true('Kitchen brightness > 0 after ON', (current_brightness(kitchen, B), B > 0)).

% 2. Turning off a specific room.
test_turn_off_specific :-
    reset_state,
    turn_on_room(living_room),
    turn_off_room(living_room),
    check_true('Living room is OFF after turn_off_room', current_light(living_room, off)),
    check_true('Living room brightness is 0 after OFF', current_brightness(living_room, 0)).

% 3. Turning on all lights.
test_all_on :-
    reset_state,
    all_lights_on,
    check_true('All rooms ON (living)', current_light(living_room, on)),
    check_true('All rooms ON (bedroom)', current_light(bedroom, on)),
    check_true('All rooms ON (kitchen)', current_light(kitchen, on)),
    check_true('All rooms ON (bathroom)', current_light(bathroom, on)).

% 4. Turning off all lights.
test_all_off :-
    reset_state,
    all_lights_off,
    check_true('All rooms OFF (living)', current_light(living_room, off)),
    check_true('All rooms OFF (bedroom)', current_light(bedroom, off)),
    check_true('All rooms OFF (kitchen)', current_light(kitchen, off)),
    check_true('All rooms OFF (bathroom)', current_light(bathroom, off)).

% 5. Changing brightness.
test_brightness :-
    reset_state,
    set_brightness(bathroom, 75),
    check_true('Bathroom ON after brightness 75', current_light(bathroom, on)),
    check_true('Bathroom brightness is 75', current_brightness(bathroom, 75)),
    set_brightness(bathroom, 0),
    check_true('Bathroom OFF after brightness 0', current_light(bathroom, off)),
    check_true('Bathroom brightness is 0', current_brightness(bathroom, 0)).

% 6. Automatic lighting based on occupancy/motion.
test_automatic_lighting :-
    reset_state,
    set_occupancy(living_room, occupied),
    set_motion(living_room, no),
    set_occupancy(kitchen, empty),
    set_motion(kitchen, no),
    set_occupancy(bathroom, empty),
    set_motion(bathroom, yes),   % motion should turn it on
    set_occupancy(bedroom, empty),
    set_motion(bedroom, no),
    apply_automatic_lighting,
    check_true('Occupied living room turns ON', current_light(living_room, on)),
    check_true('Empty/no-motion kitchen turns OFF', current_light(kitchen, off)),
    check_true('Motion in bathroom turns ON', current_light(bathroom, on)),
    check_true('Empty/no-motion bedroom turns OFF', current_light(bedroom, off)).

% 7. Energy-saving behavior.
test_energy_saving :-
    reset_state,
    set_time_mode(night),
    set_occupancy(living_room, occupied),
    set_motion(living_room, no),
    set_room_light(living_room, on),
    set_brightness(living_room, 90),
    apply_energy_saving_all,
    check_true('Night energy saving caps brightness to 50', current_brightness(living_room, 50)),
    set_occupancy(kitchen, empty),
    set_motion(kitchen, no),
    set_room_light(kitchen, on),
    set_brightness(kitchen, 70),
    apply_energy_saving_all,
    check_true('Empty room turned OFF by energy saving', current_light(kitchen, off)).

% 8. Smart modes.
test_smart_modes :-
    reset_state,
    apply_smart_mode(study),
    check_true('Study mode sets smart mode fact', current_smart_mode(study)),
    check_true('Study mode living room ON', current_light(living_room, on)),
    check_true('Study mode kitchen OFF', current_light(kitchen, off)),
    apply_smart_mode(sleep),
    check_true('Sleep mode bedroom ON', current_light(bedroom, on)),
    check_true('Sleep mode bedroom dim (10)', current_brightness(bedroom, 10)),
    check_true('Sleep mode living room OFF', current_light(living_room, off)),
    apply_smart_mode(away),
    check_true('Away mode all OFF (living)', current_light(living_room, off)),
    check_true('Away mode all OFF (bedroom)', current_light(bedroom, off)),
    check_true('Away mode all OFF (kitchen)', current_light(kitchen, off)),
    check_true('Away mode all OFF (bathroom)', current_light(bathroom, off)).

% 9. Planning from initial state to goal state (original + extended).
test_planning :-
    test1(P1),
    check_true('Test1 plan reaches default goal', plan_reaches_goal_test1(P1)),
    test2(P2),
    check_true('Test2 plan reaches default goal', plan_reaches_goal_test2(P2)),
    test3(P3),
    check_true('Test3 plan reaches default goal', plan_reaches_goal_test3(P3)),
    % Extended: plan from current dynamic state to default goal
    reset_state,
    set_room_light(living_room, off),
    set_room_light(bedroom, on),
    plan_from_current(P4),
    check_true('Plan from current state is non-empty or valid', is_list(P4)).

plan_reaches_goal_test1(Plan) :-
    Initial = [
        light_status(living_room, off),
        light_status(bedroom, on),
        light_status(kitchen, off),
        light_status(bathroom, off)
    ],
    goal_state(Goal),
    apply_actions_to_state(Plan, Initial, Final),
    goal_reached(Final, Goal).

plan_reaches_goal_test2(Plan) :-
    Initial = [
        light_status(living_room, off),
        light_status(bedroom, off),
        light_status(kitchen, on),
        light_status(bathroom, off)
    ],
    goal_state(Goal),
    apply_actions_to_state(Plan, Initial, Final),
    goal_reached(Final, Goal).

plan_reaches_goal_test3(Plan) :-
    Initial = [
        light_status(living_room, on),
        light_status(bedroom, on),
        light_status(kitchen, on),
        light_status(bathroom, on)
    ],
    goal_state(Goal),
    apply_actions_to_state(Plan, Initial, Final),
    goal_reached(Final, Goal).

% Apply planning actions to a planning-state list (not dynamic DB).
apply_actions_to_state([], State, State).
apply_actions_to_state([Action|Rest], State, FinalState) :-
    possible_action(State, Action, NextState),
    apply_actions_to_state(Rest, NextState, FinalState).

% Run all tests.
run_tests :-
    format('~n=== Smart Home Lighting Control System Tests ===~n~n'),
    catch(test_turn_on_specific, E1, (format('ERROR test_turn_on_specific: ~w~n', [E1]), fail)),
    catch(test_turn_off_specific, E2, (format('ERROR test_turn_off_specific: ~w~n', [E2]), fail)),
    catch(test_all_on, E3, (format('ERROR test_all_on: ~w~n', [E3]), fail)),
    catch(test_all_off, E4, (format('ERROR test_all_off: ~w~n', [E4]), fail)),
    catch(test_brightness, E5, (format('ERROR test_brightness: ~w~n', [E5]), fail)),
    catch(test_automatic_lighting, E6, (format('ERROR test_automatic_lighting: ~w~n', [E6]), fail)),
    catch(test_energy_saving, E7, (format('ERROR test_energy_saving: ~w~n', [E7]), fail)),
    catch(test_smart_modes, E8, (format('ERROR test_smart_modes: ~w~n', [E8]), fail)),
    catch(test_planning, E9, (format('ERROR test_planning: ~w~n', [E9]), fail)),
    format('~nAll tests passed.~n').

% Convenience alias.
run_all_tests :- run_tests.

% Compatibility alias: original project used start_gui/0 (XPCE GUI).
% The upgraded project uses a web HTML interface served by SWI-Prolog.
start_gui :-
    start_server.

% Compatibility alias for original name.
apply_actions(Plan, State, FinalState) :-
    apply_actions_to_state(Plan, State, FinalState).

% Initialize state on load (safe for consult).
:- initialization(ensure_state).
