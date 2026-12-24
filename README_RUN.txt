Smart Home Lighting Control System (SWI-Prolog)
================================================

Run from terminal (Ubuntu/Linux):
  cd /home/abdo-emad/Downloads/Smart_Home_Lighting_Control_System
  swipl -s smart_home_lighting.pl -g start_server

Then open in browser:
  http://localhost:8080

To run tests (no server):
  swipl -s smart_home_lighting.pl -g "smart_home_lighting:run_all_tests, halt."

To run original planning tests manually in SWI-Prolog:
  swipl -s smart_home_lighting.pl
  ?- test1(P).
  ?- test2(P).
  ?- test3(P).
  ?- run_tests.

Stop server:
  Press Ctrl+C in the terminal.
