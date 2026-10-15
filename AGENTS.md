# AGENTS.md — platform-ios-kit

Read `README.md` first: it is the contract. The workspace rules in `../AGENTS.md` also apply.

- Product-free: nothing here names QuizRead, QuizWord or any other product. Product values are
  host-contract members (`HostStubs/`).
- After a change run `Scripts/typecheck.sh`, then build every app that compiles the kit
  (`../quiz-word-swift/Scripts/build.sh`; QuizRead once it has moved onto the kit).
- Code and docs are English. Commit only your own hunks.
