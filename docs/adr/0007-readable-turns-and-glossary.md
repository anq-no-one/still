# 7. Readable turns and a glossary

Date: 2026-12-07

## Status

Accepted

## Context

A person and an AI assistant read the transcript. Pauses cut one answer into parts of one or two words. Speech recognition writes product names and team terms wrong, in the same way many times.

## Decision

- Join the parts of one speaker into one turn after speaker names are known. A short interjection of another person does not cut the turn. A real answer does. A turn has a maximum length, so that timestamps stay useful. Speech of unidentified people is not joined, because it can come from different people.
- Correct terms with a text file that the person edits, `glossary.txt` in the library. It syncs with the meetings. It replaces whole words only, and only the listed mistakes.
- Apply the glossary when a meeting is transcribed. Echo detection and speaker names use the words as recognized.

We did not use a language model to correct the text, because it can change the meaning with no sign of the change. We did not use fuzzy matching, because it can replace correct words.

## Consequences

A change of the glossary does not change transcripts that exist. A glossary entry that is also a normal word replaces the normal word too.
