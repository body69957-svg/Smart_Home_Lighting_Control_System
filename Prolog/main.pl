/* ============================================================
   SMART HOME LIGHTING CONTROL SYSTEM - MAIN ENTRY (Prolog)
   ------------------------------------------------------------
   Loads all 6 student modules (parts) in the correct order.
   Use this file for running the full system from SWI-Prolog.

   Example:
     swipl -s Prolog/main.pl
     ?- run_all_tests.
     ?- test1(P).
   ============================================================ */

:- module(smart_home_main, [
    start_gui/0
]).

:- use_module(smart_home).
:- use_module(server).

start_gui :-
    smart_home_server:start_server(8080).

% Convenience entry point when loaded directly.
:- initialization((
    format('~nSmart Home Prolog project loaded. Use start_gui. or run_all_tests.~n')
)).
