## 1. Behaviour

- [x] 1.1 When it is sent; test `theGatewayIsToldWhenThisMacEndsTheSession`, marker `spectra-scenario: session-termination / This Mac ends a session / who is told`. Requirement: The gateway is told when this Mac ends the session.
- [x] 1.2 What is sent, and how long it may take; test `theLastMessageIsSentOnceAndHoldsNothingUp`, marker `spectra-scenario: session-termination / The gateway does not take the last message`. Requirement: The gateway is told when this Mac ends the session.
- [x] 1.3 `make test` passes; verification: its exit status is 0.
