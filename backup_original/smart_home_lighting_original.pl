:- use_module(library(pce)).
:- use_module(library(lists)).

% Smart Home Lighting Control System
% Rooms: living_room, bedroom, kitchen, bathroom.
% Required goal: living room ON and bedroom OFF.
% Kitchen and bathroom keep their current status.

rooms([living_room, bedroom, kitchen, bathroom]).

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
    select(light_status(Room, off), State,
           light_status(Room, on), NextState).

possible_action(State, turn_off_light(Room), NextState) :-
    select(light_status(Room, on), State,
           light_status(Room, off), NextState).

% A goal is reached when every required room status matches.
goal_reached(_, []).
goal_reached(State, [light_status(Room, Status)|Rest]) :-
    member(light_status(Room, Status), State),
    goal_reached(State, Rest).

% Planning: choose an action that satisfies one unsatisfied goal.
% The visited-state check prevents repeated states.
plan(State, Goal, _, []) :-
    goal_reached(State, Goal).

plan(State, Goal, Visited, [Action|Rest]) :-
    \+ goal_reached(State, Goal),
    possible_action(State, Action, NextState),
    \+ member(NextState, Visited),
    plan(NextState, Goal, [NextState|Visited], Rest).

solve(InitialState, Plan) :-
    goal_state(Goal),
    plan(InitialState, Goal, [InitialState], Plan).

% Three required test queries.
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

% ------------------------- GUI -------------------------

start_gui :-
    new(Window, dialog('Smart Home Lighting Control')),
    send(Window, size, size(650, 520)),
    send(Window, gap, size(10, 10)),

    send(Window, append,
         label(title, 'SMART HOME LIGHTING CONTROL SYSTEM')),
    send(Window, append,
         label(subtitle, 'Logic Programming Project - Prolog')),

    send(Window, append,
         label(instruction, 'Choose the current light status of each room:')),

    send(Window, append,
         new(LivingMenu, menu('Living Room', cycle))),
    send_list(LivingMenu, append, [off, on]),
    send(LivingMenu, selection, off),

    send(Window, append,
         new(BedroomMenu, menu('Bedroom', cycle))),
    send_list(BedroomMenu, append, [off, on]),
    send(BedroomMenu, selection, on),

    send(Window, append,
         new(KitchenMenu, menu('Kitchen', cycle))),
    send_list(KitchenMenu, append, [off, on]),
    send(KitchenMenu, selection, off),

    send(Window, append,
         new(BathroomMenu, menu('Bathroom', cycle))),
    send_list(BathroomMenu, append, [off, on]),
    send(BathroomMenu, selection, off),

    send(Window, append,
         button('Generate Smart Plan',
                message(@prolog, gui_generate_plan,
                        LivingMenu, BedroomMenu,
                        KitchenMenu, BathroomMenu))),

    send(Window, append,
         button('Apply Plan',
                message(@prolog, gui_apply_plan,
                        LivingMenu, BedroomMenu,
                        KitchenMenu, BathroomMenu))),

    send(Window, append,
         label(goal_label,
               'Goal: Living Room ON | Bedroom OFF')),

    send(Window, append,
         new(Result, text_item(result,
              'Select room states, then click Generate Smart Plan.'))),
    send(Result, editable, @off),

    send(Window, append,
         button('Run Test 1', message(@prolog, gui_run_test, 1))),
    send(Window, append,
         button('Run Test 2', message(@prolog, gui_run_test, 2))),
    send(Window, append,
         button('Run Test 3', message(@prolog, gui_run_test, 3))),

    send(Window, append,
         button('Close', message(Window, destroy))),

    send(Window, open),
    retractall(gui_result_reference(_)),
    assertz(gui_result_reference(Result)).

:- dynamic gui_result_reference/1.
:- dynamic gui_last_plan/1.

gui_current_state(LivingMenu, BedroomMenu, KitchenMenu, BathroomMenu, State) :-
    get(LivingMenu, selection, Living),
    get(BedroomMenu, selection, Bedroom),
    get(KitchenMenu, selection, Kitchen),
    get(BathroomMenu, selection, Bathroom),
    State = [
        light_status(living_room, Living),
        light_status(bedroom, Bedroom),
        light_status(kitchen, Kitchen),
        light_status(bathroom, Bathroom)
    ].

gui_generate_plan(LivingMenu, BedroomMenu, KitchenMenu, BathroomMenu) :-
    gui_current_state(LivingMenu, BedroomMenu, KitchenMenu, BathroomMenu, State),
    ( solve(State, Plan) ->
        retractall(gui_last_plan(_)),
        assertz(gui_last_plan(Plan)),
        plan_text(Plan, PlanText),
        format(atom(Message),
               'PLAN FOUND~n~w~n~nGoal reached: Living Room ON, Bedroom OFF.',
               [PlanText]),
        gui_show_result(Message)
    ;
        gui_show_result('No valid plan was found.')
    ).

gui_apply_plan(LivingMenu, BedroomMenu, KitchenMenu, BathroomMenu) :-
    gui_current_state(LivingMenu, BedroomMenu, KitchenMenu, BathroomMenu, State),
    ( solve(State, Plan) ->
        apply_actions(Plan, State, FinalState),
        update_gui_menus(FinalState,
                         LivingMenu, BedroomMenu, KitchenMenu, BathroomMenu),
        plan_text(Plan, PlanText),
        format(atom(Message),
               'PLAN APPLIED SUCCESSFULLY~nActions: ~w~n~nAll goal conditions are satisfied.',
               [PlanText]),
        gui_show_result(Message)
    ;
        gui_show_result('No valid plan was found.')
    ).

apply_actions([], State, State).
apply_actions([Action|Rest], State, FinalState) :-
    possible_action(State, Action, NextState),
    apply_actions(Rest, NextState, FinalState).

update_gui_menus(State, LivingMenu, BedroomMenu, KitchenMenu, BathroomMenu) :-
    member(light_status(living_room, Living), State),
    member(light_status(bedroom, Bedroom), State),
    member(light_status(kitchen, Kitchen), State),
    member(light_status(bathroom, Bathroom), State),
    send(LivingMenu, selection, Living),
    send(BedroomMenu, selection, Bedroom),
    send(KitchenMenu, selection, Kitchen),
    send(BathroomMenu, selection, Bathroom).

gui_run_test(1) :-
    test1(Plan),
    gui_show_test(1, Plan).
gui_run_test(2) :-
    test2(Plan),
    gui_show_test(2, Plan).
gui_run_test(3) :-
    test3(Plan),
    gui_show_test(3, Plan).

gui_show_test(Number, Plan) :-
    plan_text(Plan, PlanText),
    format(atom(Message), 'TEST ~w PASSED~nPlan: ~w', [Number, PlanText]),
    gui_show_result(Message).

plan_text([], 'No actions needed.').
plan_text(Plan, Text) :-
    Plan \= [],
    maplist(action_text, Plan, ActionTexts),
    atomic_list_concat(ActionTexts, '  ->  ', Text).

action_text(turn_on_light(Room), Text) :-
    format(atom(Text), 'Turn ON ~w', [Room]).
action_text(turn_off_light(Room), Text) :-
    format(atom(Text), 'Turn OFF ~w', [Room]).

gui_show_result(Message) :-
    ( gui_result_reference(Result) ->
        send(Result, selection, Message)
    ;
        new(Dialog, dialog('Smart Home Result')),
        send(Dialog, append, label(result, Message)),
        send(Dialog, append, button('OK', message(Dialog, destroy))),
        send(Dialog, open)
    ).
