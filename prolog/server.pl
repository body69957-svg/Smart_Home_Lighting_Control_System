:- module(smart_home_server, [start_server/0, start_server/1, stop_server/0]).

:- use_module(library(http/thread_httpd)).
:- use_module(library(http/http_dispatch)).
:- use_module(library(http/http_json)).
:- use_module(library(http/http_files)).
:- use_module(library(http/http_parameters)).
:- use_module(library(http/json)).
:- use_module(library(http/http_path)).
:- use_module(library(filesex)).
:- use_module(library(option)).

:- use_module(smart_home).

/* ============================================================
   HTTP SERVER + REST API FOR SMART HOME DASHBOARD
   - Serves frontend static files
   - Exposes JSON API backed by Prolog predicates
   ============================================================ */

:- dynamic server_port/1.

% Static frontend (catch-all for non-API routes)
:- http_handler(root(.), serve_frontend, [prefix]).

% API routes
:- http_handler(root(api/state), api_state, [method(get)]).
:- http_handler(root(api/room/action), api_room_action, [method(post)]).
:- http_handler(root(api/room/brightness), api_room_brightness, [method(post)]).
:- http_handler(root(api/room/motion), api_room_motion, [method(post)]).
:- http_handler(root(api/room/occupancy), api_room_occupancy, [method(post)]).
:- http_handler(root(api/all), api_all_lights, [method(post)]).
:- http_handler(root(api/automation/apply), api_apply_automation, [method(post)]).
:- http_handler(root(api/energy/apply), api_apply_energy, [method(post)]).
:- http_handler(root(api/time_mode), api_time_mode, [method(post)]).
:- http_handler(root(api/mode), api_smart_mode, [method(post)]).
:- http_handler(root(api/plan/default), api_plan_default, [method(get)]).
:- http_handler(root(api/plan/apply), api_plan_apply, [method(post)]).
:- http_handler(root(api/plan/custom), api_plan_custom, [method(post)]).
:- http_handler(root(api/reset), api_reset, [method(post)]).
:- http_handler(root(api/health), api_health, [method(get)]).

frontend_dir(Dir) :-
    source_file(start_server, ThisFile),
    file_directory_name(ThisFile, PrologDir),
    directory_file_path(PrologDir, '../frontend', Rel),
    absolute_file_name(Rel, Dir, [file_type(directory), access(read)]).

start_server :-
    start_server(8080).

start_server(Port) :-
    smart_home:ensure_state,
    (   server_port(OldPort)
    ->  catch(http_stop_server(OldPort, []), _, true),
        retractall(server_port(_))
    ;   true
    ),
    frontend_dir(Dir),
    format('Serving frontend from: ~w~n', [Dir]),
    http_server(http_dispatch, [port(Port)]),
    asserta(server_port(Port)),
    format('~nSmart Home Lighting Control System server started.~n'),
    format('Open in browser: http://localhost:~w~n', [Port]),
    format('API base: http://localhost:~w/api/state~n', [Port]),
    format('Press Ctrl+C to stop (or run stop_server/0).~n~n').

stop_server :-
    (   server_port(Port)
    ->  catch(http_stop_server(Port, []), _, true),
        retractall(server_port(_)),
        format('Server stopped on port ~w.~n', [Port])
    ;   format('No running server recorded.~n')
    ).

/* -------------------- Static files -------------------- */

serve_frontend(Request) :-
    memberchk(path(Path), Request),
    (   is_api_path(Path)
    ->  reply_json_dict(_{ok:false, error:'Not found'}, [status(404)])
    ;   Path == '/'
    ->  serve_index_file(Request)
    ;   serve_static_asset(Request)
    ).

is_api_path(Path) :-
    sub_atom(Path, 0, _, _, '/api').

serve_index_file(Request) :-
    frontend_dir(Dir),
    directory_file_path(Dir, 'index.html', File),
    exists_file(File), !,
    http_reply_file(File, [unsafe(true)], Request).
serve_index_file(_Request) :-
    reply_json_dict(_{ok:false, error:'index.html not found'}, [status(404)]).

serve_static_asset(Request) :-
    memberchk(path(Path), Request),
    safe_rel_path(Path, Rel),
    frontend_dir(Dir),
    directory_file_path(Dir, Rel, File),
    exists_file(File), !,
    http_reply_file(File, [unsafe(true)], Request).
serve_static_asset(_Request) :-
    reply_json_dict(_{ok:false, error:'Not found'}, [status(404)]).

% Convert "/css/style.css" -> css/style.css and reject traversal.
safe_rel_path(Path, Rel) :-
    atom(Path),
    atom_concat('/', Raw, Path),
    Raw \= '',
    split_string(Raw, "/", "", Parts),
    Parts \= [],
    \+ member("", Parts),
    \+ member(".", Parts),
    \+ member("..", Parts),
    forall(member(P, Parts), valid_path_segment(P)),
    atomic_list_concat(Parts, '/', Rel).

valid_path_segment(Seg) :-
    string(Seg),
    string_codes(Seg, Codes),
    Codes \= [],
    forall(member(C, Codes), valid_path_char(C)).

valid_path_char(C) :- code_type(C, alnum), !.
valid_path_char(0'_) :- !.
valid_path_char(0'-) :- !.
valid_path_char(0'.) :- !.

/* -------------------- Helpers -------------------- */

reply_json_ok(Extra) :-
    smart_home:system_state_dict(State),
    merge_dicts(_{ok:true, state:State}, Extra, Out),
    reply_json_dict(Out).

reply_json_error(Message) :-
    reply_json_error(Message, _{}).

reply_json_error(Message, Extra) :-
    smart_home:system_state_dict(State),
    merge_dicts(_{ok:false, error:Message, state:State}, Extra, Out),
    reply_json_dict(Out, [status(400)]).

merge_dicts(D1, D2, D3) :-
    dict_pairs(D1, Tag, P1),
    dict_pairs(D2, Tag, P2),
    append(P1, P2, PAll),
    dict_pairs(D3, Tag, PAll).

read_json_body(Request, Dict) :-
    catch(http_read_json_dict(Request, Dict, [value_string_as(atom)]), _, Dict = _{}).

atom_from_dict(Dict, Key, Atom) :-
    (   get_dict(Key, Dict, Raw)
    ->  to_atom(Raw, Atom)
    ;   Atom = ''
    ).

int_from_dict(Dict, Key, Int) :-
    get_dict(Key, Dict, Raw),
    to_int(Raw, Int).

to_atom(Atom, Atom) :- atom(Atom), !.
to_atom(String, Atom) :- string(String), !, atom_string(Atom, String).
to_atom(Number, Atom) :- number(Number), !, format(atom(Atom), '~w', [Number]).
to_atom(Term, Atom) :- term_to_atom(Term, Atom).

to_int(Int, Int) :- integer(Int), !.
to_int(Number, Int) :- number(Number), !, Int is round(Number).
to_int(Atom, Int) :- atom(Atom), !, atom_number(Atom, Num), Int is round(Num).
to_int(String, Int) :- string(String), !, number_string(Num, String), Int is round(Num).

/* -------------------- API handlers -------------------- */

api_health(_Request) :-
    reply_json_dict(_{ok:true, service:'smart-home-prolog', status:'running'}).

api_state(_Request) :-
    smart_home:system_state_dict(State),
    reply_json_dict(_{ok:true, state:State}).

api_room_action(Request) :-
    read_json_body(Request, Dict),
    atom_from_dict(Dict, room, Room),
    atom_from_dict(Dict, action, Action),
    (   smart_home:room(Room),
        memberchk(Action, [on, off])
    ->  (Action == on -> smart_home:turn_on_room(Room) ; smart_home:turn_off_room(Room)),
        reply_json_ok(_{message:'Room action applied.'})
    ;   reply_json_error('Invalid room/action payload.')
    ).

api_room_brightness(Request) :-
    read_json_body(Request, Dict),
    atom_from_dict(Dict, room, Room),
    (   smart_home:room(Room),
        catch(int_from_dict(Dict, brightness, B), _, fail),
        smart_home:valid_brightness(B)
    ->  smart_home:set_brightness(Room, B),
        reply_json_ok(_{message:'Brightness updated.'})
    ;   reply_json_error('Invalid room/brightness payload (brightness must be 0-100).')
    ).

api_room_motion(Request) :-
    read_json_body(Request, Dict),
    atom_from_dict(Dict, room, Room),
    atom_from_dict(Dict, motion, Motion),
    (   smart_home:room(Room),
        smart_home:valid_motion(Motion)
    ->  smart_home:set_motion(Room, Motion),
        smart_home:room_label(Room, Label),
        format(atom(Msg), 'Motion for ~w set to ~w.', [Label, Motion]),
        smart_home:set_last_action(Msg),
        reply_json_ok(_{message:'Motion updated.'})
    ;   reply_json_error('Invalid room/motion payload.')
    ).

api_room_occupancy(Request) :-
    read_json_body(Request, Dict),
    atom_from_dict(Dict, room, Room),
    atom_from_dict(Dict, occupancy, Occ),
    (   smart_home:room(Room),
        smart_home:valid_occupancy(Occ)
    ->  smart_home:set_occupancy(Room, Occ),
        smart_home:room_label(Room, Label),
        format(atom(Msg), 'Occupancy for ~w set to ~w.', [Label, Occ]),
        smart_home:set_last_action(Msg),
        reply_json_ok(_{message:'Occupancy updated.'})
    ;   reply_json_error('Invalid room/occupancy payload.')
    ).

api_all_lights(Request) :-
    read_json_body(Request, Dict),
    atom_from_dict(Dict, action, Action),
    (   Action == on
    ->  smart_home:all_lights_on,
        reply_json_ok(_{message:'All lights turned ON.'})
    ;   Action == off
    ->  smart_home:all_lights_off,
        reply_json_ok(_{message:'All lights turned OFF.'})
    ;   reply_json_error('Invalid action. Use on/off.')
    ).

api_apply_automation(_Request) :-
    smart_home:apply_automatic_lighting,
    reply_json_ok(_{message:'Automatic lighting applied by Prolog rules.'}).

api_apply_energy(_Request) :-
    smart_home:apply_energy_saving_all,
    reply_json_ok(_{message:'Energy-saving rules applied.'}).

api_time_mode(Request) :-
    read_json_body(Request, Dict),
    atom_from_dict(Dict, mode, Mode),
    (   smart_home:valid_time_mode(Mode)
    ->  smart_home:set_time_mode(Mode),
        reply_json_ok(_{message:'Time mode updated.'})
    ;   reply_json_error('Invalid time mode. Use day/night.')
    ).

api_smart_mode(Request) :-
    read_json_body(Request, Dict),
    atom_from_dict(Dict, mode, Mode),
    (   smart_home:smart_mode_name(Mode)
    ->  smart_home:apply_smart_mode(Mode),
        reply_json_ok(_{message:'Smart mode applied.'})
    ;   reply_json_error('Invalid smart mode.')
    ).

api_plan_default(_Request) :-
    (   catch(smart_home:plan_from_current(Plan), _, fail)
    ->  smart_home:plan_text(Plan, Text),
        smart_home:current_planning_state(State),
        smart_home:goal_state(Goal),
        smart_home:state_text(State, SText),
        smart_home:state_text(Goal, GText),
        format(atom(Result),
               'PLAN (Current -> Default Goal)\nCurrent: ~w\nGoal:    ~w\nPlan:    ~w',
               [SText, GText, Text]),
        smart_home:set_last_plan_result(Result),
        smart_home:set_last_action('Generated plan from current state to default goal.'),
        maplist(action_to_dict, Plan, ActionDicts),
        reply_json_ok(_{message:'Plan generated.', plan: _{text:Text, result:Result, actions:ActionDicts}})
    ;   reply_json_error('No valid plan found for default goal.')
    ).

api_plan_apply(_Request) :-
    (   catch(smart_home:plan_and_apply_from_current(Plan), _, fail)
    ->  smart_home:plan_text(Plan, Text),
        smart_home:get_last_plan_result(Result),
        maplist(action_to_dict, Plan, ActionDicts),
        reply_json_ok(_{message:'Plan generated and applied.', plan: _{text:Text, result:Result, actions:ActionDicts}})
    ;   reply_json_error('Failed to generate/apply plan.')
    ).

api_plan_custom(Request) :-
    read_json_body(Request, Dict),
    GoalDict = Dict.get(goal, _{}),
    Rooms = [living_room, bedroom, kitchen, bathroom],
    (   catch(goal_from_dict(Rooms, GoalDict, Goal), _, fail),
        smart_home:current_planning_state(State),
        smart_home:solve_for_goal(State, Goal, Plan)
    ->  smart_home:plan_text(Plan, Text),
        smart_home:state_text(State, SText),
        smart_home:state_text(Goal, GText),
        format(atom(Result),
               'CUSTOM PLAN (Current -> Custom Goal)\nCurrent: ~w\nGoal:    ~w\nPlan:    ~w',
               [SText, GText, Text]),
        smart_home:set_last_plan_result(Result),
        smart_home:set_last_action('Generated custom plan.'),
        maplist(action_to_dict, Plan, ActionDicts),
        reply_json_ok(_{message:'Custom plan generated.', plan: _{text:Text, result:Result, actions:ActionDicts, goal:GoalDict}})
    ;   smart_home:set_last_plan_result('No valid plan was found for the custom goal.'),
        smart_home:set_last_action('Custom planning failed.'),
        reply_json_error('Invalid custom goal or no valid plan found.')
    ).

goal_from_dict([], _, []).
goal_from_dict([Room|Rest], Dict, [light_status(Room, Status)|Goals]) :-
    atom_from_dict(Dict, Room, Status),
    smart_home:valid_status(Status),
    goal_from_dict(Rest, Dict, Goals).

action_to_dict(turn_on_light(Room), _{action:turn_on_light, room:Room}).
action_to_dict(turn_off_light(Room), _{action:turn_off_light, room:Room}).

api_reset(_Request) :-
    smart_home:reset_state,
    reply_json_ok(_{message:'System reset to default state.'}).
