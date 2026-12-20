#!/usr/bin/env python3
"""Live M1 token-telemetry acceptance check for a pinned MLX-One server."""

from __future__ import annotations

import argparse
import json
import os
import statistics
import threading
import time
from concurrent.futures import ThreadPoolExecutor
from typing import Any

import httpx


def runtime(client: httpx.Client, base: str) -> dict[str, Any]:
    response = client.get(f"{base}/v1/runtime", params={"compact": "true"})
    response.raise_for_status()
    return response.json()


def request_ids(snapshot: dict[str, Any]) -> set[str]:
    return {
        row["request_id"]
        for row in snapshot.get("recent_requests", [])
        if isinstance(row, dict) and isinstance(row.get("request_id"), str)
    }


def new_rows(before: set[str], snapshot: dict[str, Any]) -> list[dict[str, Any]]:
    return [
        row for row in snapshot.get("recent_requests", [])
        if isinstance(row, dict) and row.get("request_id") not in before
    ]


def wait_for_new_row(
    client: httpx.Client, base: str, before: set[str], *, timeout: float = 15.0,
    predicate=None,
) -> dict[str, Any]:
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        rows = new_rows(before, runtime(client, base))
        for row in rows:
            if predicate is None or predicate(row):
                return row
        time.sleep(0.05)
    raise AssertionError("timed out waiting for a new completed request row")


def completion(
    client: httpx.Client, base: str, model: str, prompt: str, max_tokens: int,
) -> dict[str, Any]:
    response = client.post(
        f"{base}/v1/completions",
        json={"model": model, "prompt": prompt, "max_tokens": max_tokens},
    )
    response.raise_for_status()
    return response.json()


def cancelled_stream(
    client: httpx.Client, base: str, model: str, prompt: str, max_tokens: int,
) -> None:
    payload = {
        "model": model, "prompt": prompt, "max_tokens": max_tokens, "stream": True,
    }
    with client.stream("POST", f"{base}/v1/completions", json=payload) as response:
        response.raise_for_status()
        for line in response.iter_lines():
            if line.startswith("data: ") and '"text"' in line:
                break


def check(condition: bool, message: str, failures: list[str]) -> None:
    if not condition:
        failures.append(message)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--url", default="http://127.0.0.1:8899")
    parser.add_argument("--key", default=os.getenv("MLX_ONE_API_KEY", "localmonitor-test"))
    parser.add_argument("--model", default="Qwen/Qwen2.5-0.5B")
    parser.add_argument("--benchmark-runs", type=int, default=3)
    args = parser.parse_args()
    base = args.url.rstrip("/")
    headers = {"Authorization": f"Bearer {args.key}"} if args.key else {}
    failures: list[str] = []
    report: dict[str, Any] = {}

    with httpx.Client(headers=headers, timeout=httpx.Timeout(120.0, connect=5.0),
                      follow_redirects=False, trust_env=False) as client:
        initial = runtime(client, base)
        report["initial"] = {
            "model": initial.get("model", {}).get("id"),
            "scheduler": initial.get("scheduler"),
            "context_length": initial.get("server", {}).get("context_length"),
            "cache_prompt": initial.get("server", {}).get("cache_prompt"),
            "cache_reuse": initial.get("server", {}).get("cache_reuse"),
        }
        check(initial.get("model", {}).get("id") == args.model,
              "runtime model ID does not match the requested model", failures)
        check(initial.get("scheduler", {}).get("parallel_slots") == 2,
              "runtime parallel_slots is not 2", failures)
        check(initial.get("scheduler", {}).get("queue_capacity") == 4,
              "runtime queue_capacity is not 4", failures)
        check(initial.get("server", {}).get("context_length") == 1024,
              "runtime context_length is not 1024", failures)

        # Cold and warm requests with a prompt longer than cache_reuse=256.
        long_prompt = f"Session {time.time_ns()}. " + (
            "The quick brown fox jumps over the lazy dog. " * 40
        )
        before = request_ids(runtime(client, base))
        cold_response = completion(client, base, args.model, long_prompt, 8)
        cold = wait_for_new_row(client, base, before)
        before = request_ids(runtime(client, base))
        warm_response = completion(client, base, args.model, long_prompt, 8)
        warm = wait_for_new_row(client, base, before)
        report["cold"] = cold
        report["warm"] = warm
        cold_prompt_tokens = cold.get("prompt_tokens")
        check((cold_prompt_tokens or 0) > 256,
              "cold prompt_tokens is not longer than cache_reuse", failures)
        check(cold.get("reused_tokens") == 0, "cold request unexpectedly reused tokens", failures)
        check(cold.get("actual_prefill_tokens") == cold_prompt_tokens,
              "cold actual_prefill_tokens does not equal prompt_tokens", failures)
        check((warm.get("reused_tokens") or 0) > 0,
              "warm request did not reuse prefix tokens", failures)
        check((warm.get("actual_prefill_tokens") or 0) < (cold_prompt_tokens or 0),
              "warm request did not reduce evaluated prefill tokens", failures)
        check((warm.get("reused_tokens") or 0) + (warm.get("actual_prefill_tokens") or 0)
              == cold_prompt_tokens,
              "warm reused + evaluated tokens do not equal prompt tokens", failures)
        check(cold.get("request_id") and warm.get("request_id")
              and cold["request_id"] != warm["request_id"],
              "cold/warm request IDs are missing or not unique", failures)
        check(cold_response.get("usage", {}).get("prompt_tokens") == cold_prompt_tokens,
              "cold response usage prompt_tokens does not match runtime", failures)
        check(warm_response.get("usage", {}).get("prompt_tokens") == cold_prompt_tokens,
              "warm response usage prompt_tokens does not match runtime", failures)

        # Small output limit.
        before = request_ids(runtime(client, base))
        completion(client, base, args.model, "Write a long story about a robot.", 4)
        small = wait_for_new_row(client, base, before)
        report["small_limit"] = small
        check(small.get("generated_tokens") == 4,
              "small-limit generated_tokens is not 4", failures)
        check(small.get("finish_reason") == "length",
              "small-limit finish_reason is not length", failures)
        check(small.get("status") == "Done", "small-limit status is not Done", failures)

        # Near the 1024-token context limit.
        near_prompt = "The quick brown fox jumps over the lazy dog. " * 95
        before = request_ids(runtime(client, base))
        completion(client, base, args.model, near_prompt, 32)
        near = wait_for_new_row(client, base, before)
        report["near_context"] = near
        check(near.get("prompt_tokens") == 951,
              "near-context prompt_tokens is not 951", failures)
        check((near.get("context_used") or 0) >= 951,
              "near-context context_used is below the prompt size", failures)
        check((near.get("context_used") or 0) <= 1024,
              "near-context context_used exceeds the context limit", failures)
        check(near.get("status") == "Done", "near-context status is not Done", failures)

        # Cancelled mid-stream.
        before = request_ids(runtime(client, base))
        cancelled_stream(client, base, args.model, "Write a long story about a robot.", 256)
        cancelled = wait_for_new_row(
            client, base, before, timeout=20.0,
            predicate=lambda row: row.get("status") == "Cancelled",
        )
        report["cancelled"] = cancelled
        check(cancelled.get("finish_reason") == "cancelled",
              "cancelled finish_reason is not cancelled", failures)
        check(cancelled.get("request_id") is not None,
              "cancelled request has no request_id", failures)
        check((cancelled.get("generated_tokens") or 0) < 256,
              "cancelled request generated the full output budget", failures)

        # Concurrency probe: verify active slots and queue depth while requests overlap.
        concurrency_prompt = "The quick brown fox jumps over the lazy dog. " * 20
        before = request_ids(runtime(client, base))
        max_active = 0
        max_queue = 0
        active_snapshot: dict[str, Any] | None = None
        stop = threading.Event()

        def poll() -> None:
            nonlocal max_active, max_queue, active_snapshot
            while not stop.is_set():
                snapshot = runtime(client, base)
                scheduler = snapshot.get("scheduler", {})
                max_active = max(max_active, scheduler.get("active_slots") or 0)
                max_queue = max(max_queue, scheduler.get("queue_depth") or 0)
                active = snapshot.get("active_request")
                if active and (
                    active_snapshot is None
                    or ((active_snapshot.get("decode_tokens_per_second") or 0) <= 0
                        and (active.get("decode_tokens_per_second") or 0) > 0)
                ):
                    active_snapshot = active
                time.sleep(0.05)

        poller = threading.Thread(target=poll, daemon=True)
        poller.start()
        try:
            with ThreadPoolExecutor(max_workers=3) as pool:
                futures = [
                    pool.submit(completion, client, base, args.model, concurrency_prompt, 96)
                    for _ in range(3)
                ]
                for future in futures:
                    future.result()
        finally:
            stop.set()
            poller.join(timeout=2.0)
        report["concurrency"] = {
            "max_active_slots": max_active,
            "max_queue_depth": max_queue,
            "active_request": active_snapshot,
        }
        check(max_active >= 1, "concurrency probe never observed an active slot", failures)
        check(max_active <= 2, "concurrency probe exceeded parallel_slots=2", failures)
        check(max_queue >= 1, "concurrency probe never observed a queued request", failures)
        check(max_queue <= 4, "concurrency probe exceeded queue_capacity=4", failures)
        if active_snapshot:
            check(active_snapshot.get("request_id") is not None,
                  "active request has no request_id", failures)
            check(active_snapshot.get("model_id") == args.model,
                  "active request model_id does not match", failures)
            check(active_snapshot.get("max_tokens") == 96,
                  "active request max_tokens does not match", failures)
            check(active_snapshot.get("phase") in {"generating", "reasoning"},
                  "active request phase is not generating/reasoning", failures)
            check((active_snapshot.get("generated_tokens") or 0) > 0,
                  "active request generated_tokens is not positive", failures)
            check((active_snapshot.get("prompt_tokens") or 0) > 0,
                  "active request prompt_tokens is not positive", failures)
            check((active_snapshot.get("context_used") or 0) > 0,
                  "active request context_used is not positive", failures)
            check((active_snapshot.get("decode_tokens_per_second") or 0) > 0,
                  "active request decode rate is not positive", failures)
            check((active_snapshot.get("prefill_tokens_per_second") or 0) > 0,
                  "active request prefill rate is not positive", failures)
            check((active_snapshot.get("time_to_first_token_ms") or 0) > 0,
                  "active request TTFT is not positive", failures)

        # Repeated polls must not change the snapshot totals.
        first_poll = runtime(client, base)
        second_poll = runtime(client, base)
        first_rows = first_poll.get("recent_requests", [])
        second_rows = second_poll.get("recent_requests", [])
        report["repeated_polls"] = {
            "first_count": len(first_rows),
            "second_count": len(second_rows),
            "first_ids": [row.get("request_id") for row in first_rows],
            "second_ids": [row.get("request_id") for row in second_rows],
        }
        check(len(first_rows) == len(second_rows),
              "repeated polls changed the recent request count", failures)
        check([row.get("request_id") for row in first_rows]
              == [row.get("request_id") for row in second_rows],
              "repeated polls changed recent request IDs", failures)

        # Overhead benchmark: compare prefill and decode separately with monitor off/on.
        benchmark_base = "The quick brown fox jumps over the lazy dog. " * 40
        off_prefill: list[float] = []
        off_decode: list[float] = []
        on_prefill: list[float] = []
        on_decode: list[float] = []
        for index in range(args.benchmark_runs):
            prompt = f"Benchmark off {time.time_ns()} {index}. " + benchmark_base
            before = request_ids(runtime(client, base))
            completion(client, base, args.model, prompt, 32)
            row = wait_for_new_row(client, base, before)
            if row.get("prefill_tokens_per_second"):
                off_prefill.append(float(row["prefill_tokens_per_second"]))
            if row.get("decode_rate"):
                off_decode.append(float(row["decode_rate"]))
        for index in range(args.benchmark_runs):
            prompt = f"Benchmark on {time.time_ns()} {index}. " + benchmark_base
            before = request_ids(runtime(client, base))
            stop = threading.Event()

            def monitor_poll() -> None:
                while not stop.is_set():
                    runtime(client, base)
                    time.sleep(0.25)

            poller = threading.Thread(target=monitor_poll, daemon=True)
            poller.start()
            try:
                completion(client, base, args.model, prompt, 32)
                row = wait_for_new_row(client, base, before)
            finally:
                stop.set()
                poller.join(timeout=2.0)
            if row.get("prefill_tokens_per_second"):
                on_prefill.append(float(row["prefill_tokens_per_second"]))
            if row.get("decode_rate"):
                on_decode.append(float(row["decode_rate"]))
        report["overhead_benchmark"] = {
            "runs": args.benchmark_runs,
            "monitor_off_prefill_tok_s": off_prefill,
            "monitor_on_prefill_tok_s": on_prefill,
            "monitor_off_decode_tok_s": off_decode,
            "monitor_on_decode_tok_s": on_decode,
            "median_off_prefill_tok_s": statistics.median(off_prefill) if off_prefill else None,
            "median_on_prefill_tok_s": statistics.median(on_prefill) if on_prefill else None,
            "median_off_decode_tok_s": statistics.median(off_decode) if off_decode else None,
            "median_on_decode_tok_s": statistics.median(on_decode) if on_decode else None,
        }

    report["failures"] = failures
    print(json.dumps(report, indent=2))
    return 1 if failures else 0


if __name__ == "__main__":
    raise SystemExit(main())
