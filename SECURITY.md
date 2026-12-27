# Security policy

## Reporting a vulnerability

Please report a vulnerability privately, through GitHub: open the
[Security tab](https://github.com/ittrail/werkbank-ios/security) of this repository and choose
**Report a vulnerability**. Only the maintainers see the report. Please do not open a public
issue for anything you believe can be exploited.

If you have no GitHub account, write to [office@ittrail.at](mailto:office@ittrail.at) instead.

A useful report says:

- the version you tested, or the commit when you built from source, and the operating system;
- the iPhone or iPad and its version of iOS, or simulator or emulator;
- what runs on the other side: Werkbank with a window or the service, on which system and which version;
- what you did, what happened and what you expected.

Leave invitation links, access codes, keys and other people's data out of the report. You can
write in English or German.

## Which versions get fixes

The newest release. A fix ships as a new release, older ones get none. If you wish, the release
notes name you.

## What belongs here

The app for iPhone and iPad, its share extension and the terminal in `Terminal/`.
The connection, the pairing and the checks of everything that comes from a computer are in
[werkbank-client-kern](https://github.com/ittrail/werkbank-client-kern); if you are not sure where something belongs, report it here.

## Intended, not a finding

- **The built-in access code of the public proxy.** The app takes it from `Standard` in the
  [client core](https://github.com/ittrail/werkbank-client-kern). It is in every copy on purpose, belongs to the public proxy
  run by IT-Trail GmbH and is not a secret. It opens no computer and decrypts nothing. It only allows the proxy to lock out old
  versions later by changing the code. No other proxy ever gets it.
- **"Work" means full power.** Whoever holds the unlocked iPhone or iPad can do everything through agents and terminals that the
  account on the computer can. That is why the app locks itself as soon as a connection may work. A way around the lock is a finding.
- **What the proxy sees.** It knows which device IDs are online from which IP address, who is
  connected to whom, when, and how much is transferred. It can refuse, delay or cut connections.
  Reading or changing content, posing as a device or undoing a pairing would be a finding.
- **Copies of files** that you open lie unencrypted in the cache of the app, protected by the phone. They are deleted as soon as one
  side ends the pairing.
