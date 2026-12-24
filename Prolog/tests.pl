% Existing regression tests for the six parts.

initial_state(State) :-
    findall(light_status(Room, Status),
            room_defaults(Room, _, Status, _, _), State).

% Original planning tests (preserved).
test1(Plan) :-
    initial_state(State),
    solve(State, Plan).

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

% Helper for PASS/FAIL output.
check_true(Label, Goal) :-
    (   call(Goal)
    ->  format('PASS: ~w~n', [Label])
    ;   format('FAIL: ~w~n', [Label]),
        throw(test_failed(Label))
    ).

test_turn_on_specific :-
    reset_state,
    turn_off_room(kitchen),
    turn_on_room(kitchen),
    check_true('Kitchen is ON after turn_on_room', current_light(kitchen, on)),
    check_true('Kitchen brightness > 0 after ON', (current_brightness(kitchen, B), B > 0)).

test_turn_off_specific :-
    reset_state,
    turn_on_room(living_room),
    turn_off_room(living_room),
    check_true('Living room is OFF after turn_off_room', current_light(living_room, off)),
    check_true('Living room brightness is 0 after OFF', current_brightness(living_room, 0)).

test_all_on :-
    reset_state,
    all_lights_on,
    check_true('All rooms ON (living)', current_light(living_room, on)),
    check_true('All rooms ON (bedroom)', current_light(bedroom, on)),
    check_true('All rooms ON (kitchen)', current_light(kitchen, on)),
    check_true('All rooms ON (bathroom)', current_light(bathroom, on)).

test_all_off :-
    reset_state,
    all_lights_off,
    check_true('All rooms OFF (living)', current_light(living_room, off)),
    check_true('All rooms OFF (bedroom)', current_light(bedroom, off)),
    check_true('All rooms OFF (kitchen)', current_light(kitchen, off)),
    check_true('All rooms OFF (bathroom)', current_light(bathroom, off)).

test_brightness :-
    reset_state,
    set_brightness(bathroom, 75),
    check_true('Bathroom ON after brightness 75', current_light(bathroom, on)),
    check_true('Bathroom brightness is 75', current_brightness(bathroom, 75)),
    set_brightness(bathroom, 0),
    check_true('Bathroom OFF after brightness 0', current_light(bathroom, off)),
    check_true('Bathroom brightness is 0', current_brightness(bathroom, 0)).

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

test_planning :-
    test1(P1),
    check_true('Test1 plan reaches default goal', plan_reaches_goal_test1(P1)),
    test2(P2),
    check_true('Test2 plan reaches default goal', plan_reaches_goal_test2(P2)),
    test3(P3),
    check_true('Test3 plan reaches default goal', plan_reaches_goal_test3(P3)),
    reset_state,
    set_room_light(living_room, off),
    set_room_light(bedroom, on),
    plan_from_current(P4),
    check_true('Plan from current state is non-empty or valid', is_list(P4)).

plan_reaches_goal_test1(Plan) :-
    initial_state(Initial),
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

apply_actions_to_state([], State, State).
apply_actions_to_state([Action|Rest], State, FinalState) :-
    possible_action(State, Action, NextState),
    apply_actions_to_state(Rest, NextState, FinalState).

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

run_all_tests :- run_tests.

apply_actions(Plan, State, FinalState) :-
    apply_actions_to_state(Plan, State, FinalState).
