# 6. Follow audio device changes during a call

Date: 2026-12-04

## Context

In 2.0.4, every call recorded with AirPods Max had a call track half as long as the call. A Bluetooth headset changes from 48 kHz to 24 kHz when a call starts. The process tap kept the format from the start, so the call audio was written at double speed. The same change stops `AVAudioEngine`, so one microphone track stopped after 6 seconds.

## Decisions

**Read the sample rate of the tap device when it changes.** A property listener on the aggregate device updates the format that the IO block uses. The writer makes a new converter when the input format changes.

**Restart a track that receives no audio for 3 seconds.** A running tap device and the microphone engine deliver buffers also during silence, so a gap means that capture stopped. The microphone also restarts on `AVAudioEngineConfigurationChange` when the engine has stopped. A restart keeps the same file.

**Restart the microphone with a new `AVAudioEngine`.** An engine keeps the input format from before the device change. In 2.0.6 a restart installed a tap with this old format, and AVFoundation raised an Objective-C exception. Swift can not catch it, and it blocked the main queue: Still did not stop the recording at the end of the call. On macOS 27 and iOS 27 the recorder also uses the tap function that returns an error, so a second change during the restart fails safely and the next check tries again.

**Fill gaps with silence from host time.** When a buffer arrives later than the end of the previous one by more than 0.25 seconds, the writer writes silence first. The two tracks stay aligned after a restart.

**Use the host clock when a buffer has no valid host time.** An invalid timestamp can contain a nonzero value. The recorders read the host clock at the callback in this case so that the writer does not turn an invalid timestamp into a long silence. The writer discards a buffer if its host time is zero.

**Tell the person when call audio does not arrive for 10 seconds.** The menu shows the warning while the call continues. We do not stop the recording, because the microphone track is still useful.
