## MODIFIED Requirements

### Requirement: The log of the system tells why no tunnel program was accepted

The tunnel program, when it is started for a connection, and the sign-in program that waits for it SHALL write each step of the Examples to the log of the system, with the subsystem `org.psychquant.che-vpn`. From these records a tunnel program that did not start, one that ended by itself and one that connected but was not accepted SHALL be told apart. The failure stays `timeout` for all three, because what the person does is the same.

A record SHALL be one of a fixed list of sentences. It SHALL NOT hold an address, an account, a path, a number or anything the server gave.

The system adds the path of the program and the number of the user to each entry; the documents SHALL say so.

No executable check: that the record of a program that runs as root is kept. It needs the authorization of the person; the same function writes it, and the records of the test program are read back.

#### Scenario: A record is written

- **WHEN** one of the programs writes a record
- **THEN** the log of the system holds that sentence under the subsystem, at a level that is kept on the disk

#### Scenario: The tunnel program did not arrive

- **WHEN** the sign-in program waits for the tunnel program after the authorization
- **THEN** both write what the Examples say

##### Example: what the tunnel program writes

| The tunnel program | Records after that it started |
| ------------------ | ----------------------------- |
| has other arguments, or does not run as root | it was not started in the way the authorization starts it |
| cannot turn off core files | that |
| does not reach the sign-in program | that |
| connects | that it connected, and that it ended when it does |

##### Example: what the sign-in program writes

| What arrives | Records |
| ------------ | ------- |
| nothing, until the time is over | no tunnel program arrived in time |
| the tunnel program, which left before it was accepted | a program was not accepted or had left; no tunnel program arrived in time |
| another program | a program was not accepted or had left; no tunnel program arrived in time |
| another program, and then the tunnel program | a program was not accepted or had left; the tunnel program was accepted |
| nothing, because the person did not allow it | none |
