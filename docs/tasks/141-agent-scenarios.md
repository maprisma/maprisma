# 141 · User-controlled tuning and more agent scenarios

## Goal

Keep personal scenario history specific to the user's own tests. Support more
agents through isolated local processes and make background tuning optional.

## Routes

Extend settings.get and settings.update with llama_auto_tune, default false.
Document skipped and partial outcomes in models.monitor. Extend the existing
models.benchmark capabilities without changing request or score formats.

## UI

Add a Linux preference for background llama.cpp testing and application.
Explain the Diagnostics fallback when the selected agent lacks a unique local
model. Translate the controls and update all eight editions of the manual.

## Acceptance

- Leave manual tuning available with the preference off. Distinguish skipped,
  partial and successful measurements. Never import development scores.
- Verify temporary Oh My Pi, OpenCode and DeepSeek Harness processes with
  synthetic responses and a private file. Require a supported local endpoint,
  model, context and sandbox. Verify follow-ups only for session-capable agents.
- Exercise UI routing, settings, request validation, profile readers and score
  handling without running real models or changing personal profiles.
