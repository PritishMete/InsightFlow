"""NVIDIA NIM transport. ADK handles sessions and instructions only."""
import logging
import os

import httpx

logger = logging.getLogger(__name__)
BASE_URL = "https://integrate.api.nvidia.com/v1"
DEFAULT_MODEL = "nvidia/nemotron-3.5-lightning-30b-a3b"


async def complete(prompt, *, system="", model=None):
    key = os.getenv("NVIDIA_API_KEY", "").strip()
    if not key:
        raise RuntimeError("NVIDIA_API_KEY is required for NIM inference")
    base = os.getenv("NVIDIA_BASE_URL", BASE_URL).rstrip("/")
    if base != BASE_URL:
        raise RuntimeError("Unexpected NVIDIA API origin")
    model = model or os.getenv("NVIDIA_MODEL") or DEFAULT_MODEL
    messages = [{"role": "system", "content": system}] if system else []
    messages.append({"role": "user", "content": prompt})
    try:
        async with httpx.AsyncClient(timeout=25, follow_redirects=False) as client:
            response = await client.post(
                base + "/chat/completions",
                headers={"Authorization": "Bearer " + key},
                json={"model": model, "messages": messages, "temperature": 0,
                      "max_tokens": 4096, "chat_template_kwargs": {"enable_thinking": False}},
            )
            response.raise_for_status()
        choice = response.json()["choices"][0]
        answer = choice["message"]["content"]
        if not isinstance(answer, str) or not answer.strip() or choice.get("finish_reason") == "length":
            raise ValueError("Incomplete model output")
    except (httpx.HTTPError, KeyError, IndexError, TypeError, ValueError) as exc:
        status = getattr(getattr(exc, "response", None), "status_code", None)
        logger.warning("NIM inference failed status=%s type=%s", status, type(exc).__name__)
        raise RuntimeError("NVIDIA NIM inference failed") from None
    logger.info("NIM inference completed model=%s", model)
    return answer.strip()


def agent_model():
    # Keep ADK out of the Lambda health and deterministic request paths.
    from google.adk.models.base_llm import BaseLlm
    from google.adk.models.llm_response import LlmResponse
    from google.genai import types

    class NimModel(BaseLlm):
        async def generate_content_async(self, llm_request, stream=False):
            system = llm_request.config.system_instruction or ""
            if not isinstance(system, str):
                system = "\n".join(p.text for p in system.parts if p.text)
            prompt = "\n".join(
                p.text for content in llm_request.contents for p in content.parts if p.text
            )
            text = await complete(prompt, system=system, model=self.model)
            yield LlmResponse(content=types.Content(role="model", parts=[types.Part(text=text)]))

    return NimModel(model=os.getenv("NVIDIA_MODEL") or DEFAULT_MODEL)
