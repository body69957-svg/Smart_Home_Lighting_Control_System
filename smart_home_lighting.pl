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
    run_all_tests/0
]).

% Compatibility wrapper kept at project root.
% The project is now organized as:
%   Prolog/smart_home.pl  -> core logic (facts/rules/planning)
%   Prolog/server.pl      -> HTTP server + API + frontend serving
%   GUI/                  -> frontend (HTML/CSS/JS/assets)

:- use_module('Prolog/smart_home.pl').
:- use_module('Prolog/server.pl').

% Re-export common predicates for convenience when loading this file directly.
reset_state :- smart_home:reset_state.
solve(InitialState, Plan) :- smart_home:solve(InitialState, Plan).
test1(Plan) :- smart_home:test1(Plan).
test2(Plan) :- smart_home:test2(Plan).
test3(Plan) :- smart_home:test3(Plan).
run_tests :- smart_home:run_tests.
run_all_tests :- smart_home:run_all_tests.

start_gui :-
    start_server(8080).

start_server :- smart_home_server:start_server.
start_server(Port) :- smart_home_server:start_server(Port).
stop_server :- smart_home_server:stop_server.
