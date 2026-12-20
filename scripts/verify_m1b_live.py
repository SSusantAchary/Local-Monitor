#!/usr/bin/env python3
"""Live M1b token-calculator exactness check against a pinned MLX-One server."""

from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
from types import SimpleNamespace
from typing import Any

import httpx

from mlx_one.engine.prompts import prepare_chat, prepare_completion
from mlx_one.text.counting import count_chat, count_plain_text, load_tokenizer_entry

CACHE = Path.home() / ".cache" / "huggingface" / "hub"
QWEN = CACHE / "models--Qwen--Qwen2.5-0.5B" / "snapshots" / "060db6499f32faf8b98477b0a26969ef7d8b9987"
LFM = CACHE / "models--LiquidAI--LFM2-350M" / "snapshots" / "f37d3f5c8c5484bc01dad379a595cf4c68c4e70e"
GPT = CACHE / "models--unsloth--gpt-oss-20b" / "snapshots" / "30061408d1b88e5da5a2ca4583adc4ee93028781"


def check(condition: bool, message: str, failures: list[str]) -> None:
    if not condition:
        failures.append(message)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--url", default="http://127.0.0.1:8899")
    parser.add_argument("--key", default=os.getenv("MLX_ONE_API_KEY", "localmonitor-test"))
    args = parser.parse_args()
    base = args.url.rstrip("/")
    headers = {"Authorization": f"Bearer {args.key}"} if args.key else {}
    failures: list[str] = []
    report: dict[str, Any] = {}

    entries = {
        "Qwen/Qwen2.5-0.5B": load_tokenizer_entry(QWEN, model_id="Qwen/Qwen2.5-0.5B"),
        "LFM2-350M": load_tokenizer_entry(LFM, model_id="LFM2-350M"),
    }
    gpt = load_tokenizer_entry(GPT, model_id="gpt-oss-20b", model_type="gpt_oss")

    with httpx.Client(headers=headers, timeout=httpx.Timeout(30.0, connect=5.0),
                      follow_redirects=False, trust_env=False) as client:
        tokenizers = client.get(f"{base}/v1/tokenizers")
        tokenizers.raise_for_status()
        listed = {item["id"]: item for item in tokenizers.json()["data"]}
        report["tokenizers"] = listed
        check("Qwen/Qwen2.5-0.5B" in listed, "loaded Qwen tokenizer is not listed", failures)
        check("LFM2-350M" in listed, "LFM2 tokenizer-only catalog entry is not listed", failures)
        check(listed.get("Qwen/Qwen2.5-0.5B", {}).get("architecture") == "qwen2",
              "Qwen architecture metadata is wrong", failures)
        check(listed.get("LFM2-350M", {}).get("architecture") == "lfm2",
              "LFM2 architecture metadata is wrong", failures)

        before = client.get(f"{base}/v1/runtime", params={"compact": "true"}).json()
        texts = [
            "",
            "   \n\t",
            "Hello 🌍 你好 مرحبا",
            "def add(a, b):\n    return a + b\n",
        ]
        messages = [
            {"role": "system", "content": "You are concise."},
            {"role": "user", "content": "Hello 🌍 你好"},
        ]
        report["plain"] = {}
        report["chat"] = {}
        for model_id, entry in entries.items():
            bundle = SimpleNamespace(
                tokenizer=entry.tokenizer,
                chat_template=entry.chat_template,
                architecture=entry.architecture,
                context_length=entry.context_length or 100_000,
            )
            context = entry.context_length or 100_000
            plain_results = []
            for text in texts:
                response = client.post(f"{base}/v1/tokenize", json={
                    "model": model_id, "mode": "plain", "text": text,
                    "special_tokens": "none", "include_token_ids": True,
                })
                response.raise_for_status()
                payload = response.json()
                expected = list(entry.tokenizer.encode(text))
                check(payload["token_ids"] == expected,
                      f"{model_id} plain token IDs differ for {text!r}", failures)
                check(payload["token_count"] == len(expected),
                      f"{model_id} plain token count differs for {text!r}", failures)
                plain_results.append({"text": text, "token_count": payload["token_count"]})
                if text:
                    completion = client.post(f"{base}/v1/tokenize", json={
                        "model": model_id, "mode": "plain", "text": text,
                        "special_tokens": "completion", "include_token_ids": True,
                    })
                    completion.raise_for_status()
                    completion_payload = completion.json()
                    prepared = prepare_completion(bundle, text, 1, context)
                    check(tuple(completion_payload["token_ids"]) == prepared.token_ids,
                          f"{model_id} completion token IDs differ for {text!r}", failures)
            report["plain"][model_id] = plain_results
            chat = client.post(f"{base}/v1/tokenize", json={
                "model": model_id, "mode": "chat", "messages": messages,
                "include_token_ids": True,
            })
            chat.raise_for_status()
            chat_payload = chat.json()
            prepared_chat = prepare_chat(bundle, messages, 1, context)
            check(tuple(chat_payload["token_ids"]) == prepared_chat.token_ids,
                  f"{model_id} chat token IDs differ", failures)
            check(chat_payload["breakdown"][-1]["cumulative_tokens"] == chat_payload["token_count"],
                  f"{model_id} chat breakdown total differs", failures)
            report["chat"][model_id] = {
                "token_count": chat_payload["token_count"],
                "breakdown": chat_payload["breakdown"],
            }

        # Switching models for the same text must use each model's tokenizer.
        switch_text = "Hello 🌍 你好"
        qwen_switch = client.post(f"{base}/v1/tokenize", json={
            "model": "Qwen/Qwen2.5-0.5B", "mode": "plain", "text": switch_text,
            "include_token_ids": True,
        }).json()
        lfm_switch = client.post(f"{base}/v1/tokenize", json={
            "model": "LFM2-350M", "mode": "plain", "text": switch_text,
            "include_token_ids": True,
        }).json()
        check(qwen_switch["token_ids"] == list(entries["Qwen/Qwen2.5-0.5B"].tokenizer.encode(switch_text)),
              "Qwen model-switch count is wrong", failures)
        check(lfm_switch["token_ids"] == list(entries["LFM2-350M"].tokenizer.encode(switch_text)),
              "LFM2 model-switch count is wrong", failures)
        report["model_switch"] = {
            "qwen": qwen_switch["token_count"],
            "lfm": lfm_switch["token_count"],
        }

        # Tools are supported only where the inference path supports them.
        tools = [{
            "type": "function",
            "function": {
                "name": "get_weather",
                "description": "Get weather",
                "parameters": {
                    "type": "object",
                    "properties": {"city": {"type": "string"}},
                    "required": ["city"],
                },
            },
        }]
        qwen_tools = client.post(f"{base}/v1/tokenize", json={
            "model": "Qwen/Qwen2.5-0.5B", "mode": "chat", "messages": messages,
            "tools": tools,
        })
        check(qwen_tools.status_code == 400,
              "Qwen tools request should be rejected as unsupported", failures)
        check(qwen_tools.json().get("error", {}).get("type") == "capability_error",
              "Qwen tools error type is not capability_error", failures)
        gpt_bundle = SimpleNamespace(
            tokenizer=gpt.tokenizer, chat_template=gpt.chat_template,
            architecture=gpt.architecture, context_length=gpt.context_length or 100_000,
        )
        gpt_count = count_chat(gpt, messages, tools=tools, tool_choice="auto",
                               include_token_ids=True)
        gpt_prepared = prepare_chat(
            gpt_bundle, messages, 1, gpt.context_length or 100_000,
            rendering_options={"tools": tools, "tool_choice": "auto",
                               "parallel_tool_calls": None},
        )
        check(tuple(gpt_count["token_ids"]) == gpt_prepared.token_ids,
              "GPT-OSS tool chat count differs from prepared tokens", failures)
        report["tools"] = {
            "qwen_status": qwen_tools.status_code,
            "gpt_oss_token_count": gpt_count["token_count"],
        }

        # Unknown tokenizer and unavailable template paths.
        missing = client.post(f"{base}/v1/tokenize", json={
            "model": "missing-tokenizer", "mode": "plain", "text": "hi",
        })
        check(missing.status_code == 404, "unknown tokenizer should return 404", failures)
        report["missing_status"] = missing.status_code

        # Counting must not generate or persist request text.
        after = client.get(f"{base}/v1/runtime", params={"compact": "true"}).json()
        check(after["scheduler"]["submitted_requests"] == before["scheduler"]["submitted_requests"],
              "token counting changed submitted_requests", failures)
        check(after["recent_requests"] == before["recent_requests"],
              "token counting changed recent_requests", failures)
        report["runtime_unchanged"] = {
            "submitted_before": before["scheduler"]["submitted_requests"],
            "submitted_after": after["scheduler"]["submitted_requests"],
            "recent_before": len(before["recent_requests"]),
            "recent_after": len(after["recent_requests"]),
        }

    report["failures"] = failures
    print(json.dumps(report, indent=2))
    return 1 if failures else 0


if __name__ == "__main__":
    raise SystemExit(main())
