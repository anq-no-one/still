# 3. Check Call Audio with a process tap

Date 2026-12-01

## Context

macOS gave Still access during recording while the setup window still showed Allow. Setup used a private permission check. The Allow button created a tap without starting audio input.

## Decision

Start a private Core Audio tap when the person selects Check Access. This is the same start sequence that macOS uses to ask for permission during a recording. The tap gets only Still's own muted test signal and does not save audio.

Show Verified only after the tap receives a signal. A failed check can also mean that an audio device is unavailable, so setup gives the person a way to open System Settings and try again.

Remember a successful check to keep setup from opening on each launch. Each new app session starts with an unchecked status. The menu always lets the person open setup to check again.
