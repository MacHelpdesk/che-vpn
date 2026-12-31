## MODIFIED Requirements

### Requirement: The privileged program takes another address and nothing else

The request to put the network settings back SHALL carry the settings to apply. The privileged program SHALL compare them itself with those it applied when the connection was set up, and SHALL refuse them, without changing anything, when they differ in anything but the address of this Mac and the address of the gateway, which only says what stays outside the tunnel. It SHALL do the same with settings it cannot read, and when the network settings are not withdrawn. When no complete settings follow the request at all, it cannot tell where the next request starts: it SHALL end as when it is asked for the end, with the network settings withdrawn.

When the address differs, it SHALL put the new address on the interface first and check that the interface has it. When that fails, it SHALL add no route and no DNS and refuse the request.

#### Scenario: The privileged program is asked to put the network back

- **WHEN** the network settings are withdrawn and the sign-in program asks for settings to be applied
- **THEN** the privileged program applies them when they are those of the set-up or differ in these addresses only, and otherwise refuses them and changes nothing

##### Example: what it takes

| Settings in the request | Done to the Mac | Answer |
| ----------------------- | --------------- | ------ |
| those of the set-up | routes, DNS | done |
| another address | address, routes, DNS | done |
| another address of the gateway | routes around that one, DNS | done |
| another address of the gateway, in the scope of a limited connection | the addresses of the scope without that one | done |
| another address and another range | nothing | refused |
| not limited, when those of the set-up are limited | nothing | refused |
| not settings at all | nothing | refused |
