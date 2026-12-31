# 147 · Recover from a tuning attempt that exceeds available memory

## Goal

Try smaller settings automatically during measurements that control context or physical batch. Keep the saved window until the user explicitly approves a reduction in Advanced.

## Routes

Document optional ctx and ubatch on measured rows withheld from the models.tune preview. Keep the task envelope, goals and apply flow.

## UI

Show the measured values beside the existing Advanced instruction. Document the retries in the tuning chapter. Keep fixed draft tests, native Strata tuning and timing of already loaded models unchanged.

## Acceptance

- Exercise a 98,304 token preset with physical batch 1,024 and a successful 90,112 token retry at 512. Verify the memory reserve, bounded failures, fingerprint and unchanged settings.
- Check normal benchmark recovery with smaller measured batches. Keep a safe winner after a failed expansion.
- Check Ollama fallback above the baseline and stop for wrong models or busy servers. Accept only measured sizes within budget.
- Verify that the result shows both values and offers no automatic reduction.
