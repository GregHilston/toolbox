{
  "providers": {
    "litellm": {
      "baseUrl": "https://llm.grehg2.xyz/v1",
      "api": "openai-completions",
      "apiKey": "{{ op://Infra/LiteLLM/master_key }}",
      "compat": {
        "supportsDeveloperRole": false,
        "supportsReasoningEffort": false
      },
      "models": [
        {
          "id": "local-small",
          "name": "local-small: Qwen4 35B, thinking off, first machine that answers",
          "contextWindow": 65536,
          "maxTokens": 32768,
          "input": ["text", "image"],
          "cost": { "input": 0, "output": 0, "cacheRead": 0, "cacheWrite": 0 }
        },
        {
          "id": "local-lab",
          "name": "local-lab: the same model, for unattended jobs",
          "contextWindow": 65536,
          "maxTokens": 32768,
          "input": ["text", "image"],
          "cost": { "input": 0, "output": 0, "cacheRead": 0, "cacheWrite": 0 }
        },
        {
          "id": "local-big",
          "name": "local-big: Qwen3.8 Flash-Next on Strata",
          "contextWindow": 65536,
          "maxTokens": 32768,
          "input": ["text"],
          "cost": { "input": 0, "output": 0, "cacheRead": 0, "cacheWrite": 0 }
        },
        {
          "id": "cloud",
          "name": "cloud: GOAT, Go, Luna, DeepSeek (Luna before GOAT at peak; Zro off)",
          "reasoning": true,
          "thinkingLevelMap": {
            "minimal": null,
            "low": "low",
            "medium": null,
            "high": "high",
            "max": "max"
          },
          "contextWindow": 1000000,
          "maxTokens": 384000,
          "input": ["text", "image"],
          "cost": { "input": 0.3, "output": 1.2, "cacheRead": 0.006, "cacheWrite": 0 },
          "compat": {
            "supportsStore": false,
            "supportsDeveloperRole": false,
            "maxTokensField": "max_tokens",
            "requiresReasoningContentOnAssistantMessages": true,
            "thinkingFormat": "deepseek",
            "supportsStrictMode": true,
            "supportsReasoningEffort": true
          },
          "inputLimits": {
            "images": {
              "resize": { "maxWidth": 2000, "maxHeight": 2000, "maxBytes": 4718592, "jpegQuality": 80 }
            }
          }
        },
        {
          "id": "cloud-zro",
          "name": "cloud-zro: Flash on Zro's free plan only",
          "reasoning": true,
          "thinkingLevelMap": {
            "minimal": null,
            "low": "low",
            "medium": null,
            "high": "high",
            "max": "max"
          },
          "contextWindow": 1000000,
          "maxTokens": 384000,
          "input": ["text", "image"],
          "cost": { "input": 0.3, "output": 1.2, "cacheRead": 0.006, "cacheWrite": 0 },
          "compat": {
            "supportsStore": false,
            "supportsDeveloperRole": false,
            "maxTokensField": "max_tokens",
            "requiresReasoningContentOnAssistantMessages": true,
            "thinkingFormat": "deepseek",
            "supportsStrictMode": true,
            "supportsReasoningEffort": true
          },
          "inputLimits": {
            "images": {
              "resize": { "maxWidth": 2000, "maxHeight": 2000, "maxBytes": 4718592, "jpegQuality": 80 }
            }
          }
        },
        {
          "id": "cloud-goat",
          "name": "cloud-goat: Flash on Command Code GOAT only (flat fee, ZDR)",
          "reasoning": true,
          "thinkingLevelMap": {
            "minimal": null,
            "low": "low",
            "medium": null,
            "high": "high",
            "max": "max"
          },
          "contextWindow": 1000000,
          "maxTokens": 384000,
          "input": ["text", "image"],
          "cost": { "input": 0.3, "output": 1.2, "cacheRead": 0.006, "cacheWrite": 0 },
          "compat": {
            "supportsStore": false,
            "supportsDeveloperRole": false,
            "maxTokensField": "max_tokens",
            "requiresReasoningContentOnAssistantMessages": true,
            "thinkingFormat": "deepseek",
            "supportsStrictMode": true,
            "supportsReasoningEffort": true
          },
          "inputLimits": {
            "images": {
              "resize": { "maxWidth": 2000, "maxHeight": 2000, "maxBytes": 4718592, "jpegQuality": 80 }
            }
          }
        },
        {
          "id": "cloud-go",
          "name": "cloud-go: Flash on OpenCode Go only (flat fee)",
          "reasoning": true,
          "thinkingLevelMap": {
            "minimal": null,
            "low": "low",
            "medium": null,
            "high": "high",
            "max": "max"
          },
          "contextWindow": 1000000,
          "maxTokens": 384000,
          "input": ["text", "image"],
          "cost": { "input": 0.3, "output": 1.2, "cacheRead": 0.006, "cacheWrite": 0 },
          "compat": {
            "supportsStore": false,
            "supportsDeveloperRole": false,
            "maxTokensField": "max_tokens",
            "requiresReasoningContentOnAssistantMessages": true,
            "thinkingFormat": "deepseek",
            "supportsStrictMode": true,
            "supportsReasoningEffort": true
          },
          "inputLimits": {
            "images": {
              "resize": { "maxWidth": 2000, "maxHeight": 2000, "maxBytes": 4718592, "jpegQuality": 80 }
            }
          }
        },
        {
          "id": "cloud-luna",
          "name": "cloud-luna: GPT-5.6 Luna on ChatGPT Plus only (flat fee)",
          "reasoning": true,
          "thinkingLevelMap": {
            "minimal": null,
            "low": "low",
            "medium": "medium",
            "high": "high",
            "max": "xhigh"
          },
          "contextWindow": 1050000,
          "maxTokens": 128000,
          "input": ["text", "image"],
          "cost": { "input": 0.3, "output": 1.2, "cacheRead": 0.006, "cacheWrite": 0 },
          "compat": {
            "supportsStore": false,
            "supportsDeveloperRole": false,
            "maxTokensField": "max_tokens",
            "supportsStrictMode": true,
            "supportsReasoningEffort": true
          },
          "inputLimits": {
            "images": {
              "resize": { "maxWidth": 2000, "maxHeight": 2000, "maxBytes": 4718592, "jpegQuality": 80 }
            }
          }
        },
        {
          "id": "cloud-deepseek",
          "name": "cloud-deepseek: Flash on DeepSeek directly (metered)",
          "reasoning": true,
          "thinkingLevelMap": {
            "minimal": null,
            "low": "low",
            "medium": null,
            "high": "high",
            "max": "max"
          },
          "contextWindow": 1000000,
          "maxTokens": 384000,
          "input": ["text", "image"],
          "cost": { "input": 0.3, "output": 1.2, "cacheRead": 0.006, "cacheWrite": 0 },
          "compat": {
            "supportsStore": false,
            "supportsDeveloperRole": false,
            "maxTokensField": "max_tokens",
            "requiresReasoningContentOnAssistantMessages": true,
            "thinkingFormat": "deepseek",
            "supportsStrictMode": true,
            "supportsReasoningEffort": true
          },
          "inputLimits": {
            "images": {
              "resize": { "maxWidth": 2000, "maxHeight": 2000, "maxBytes": 4718592, "jpegQuality": 80 }
            }
          }
        }
      ]
    },
    "moria": {
      "baseUrl": "http://100.115.155.85:8000/v1",
      "api": "openai-completions",
      "apiKey": "!\"${TOOLBOX_HOME:-$HOME/Git/toolbox}/bin/with-secrets\" OMLX_API_KEY -- printenv OMLX_API_KEY",
      "compat": { "supportsDeveloperRole": false, "supportsReasoningEffort": false },
      "models": [
        {
          "id": "Qwen4-35B-A3B-unsloth-MLX-4bit",
          "name": "moria fast: Qwen4 35B",
          "reasoning": true,
          "thinkingLevelMap": { "minimal": null, "low": null, "medium": "medium", "high": null, "xhigh": null, "max": null },
          "samplingParamsByThinkingLevel": {
            "off": { "temperature": 0.7, "top_p": 0.8, "top_k": 20, "min_p": 0, "presence_penalty": 1.5 }
          },
          "contextWindow": 262144,
          "maxTokens": 32768,
          "input": ["text", "image"],
          "cost": { "input": 0, "output": 0, "cacheRead": 0, "cacheWrite": 0 },
          "compat": { "thinkingFormat": "qwen-chat-template" }
        },
        {
          "id": "Muse-Glimmer-1.5-30B-oQ4e",
          "name": "moria code: Muse Glimmer 1.5 30B",
          "reasoning": true,
          "thinkingLevelMap": {
            "off": null,
            "minimal": null,
            "low": "low",
            "medium": "medium",
            "high": "high",
            "xhigh": "xhigh",
            "max": null
          },
          "contextWindow": 65536,
          "maxTokens": 32768,
          "input": ["text", "image"],
          "cost": { "input": 0, "output": 0, "cacheRead": 0, "cacheWrite": 0 },
          "compat": { "supportsReasoningEffort": true }
        },
        {
          "id": "qwen3.8-flash-next-iq3_s",
          "name": "moria big: Qwen3.8 Flash-Next",
          "baseUrl": "http://100.115.155.85:8080/v1",
          "reasoning": true,
          "thinkingLevelMap": {
            "off": "none",
            "minimal": null,
            "low": "low",
            "medium": "medium",
            "high": null,
            "xhigh": null,
            "max": null
          },
          "contextWindow": 200000,
          "maxTokens": 32768,
          "input": ["text"],
          "cost": { "input": 0, "output": 0, "cacheRead": 0, "cacheWrite": 0 },
          "compat": { "supportsReasoningEffort": true }
        }
      ]
    },
    "bree": {
      "baseUrl": "http://100.116.111.77:8080/v1",
      "api": "openai-completions",
      "apiKey": "!\"${TOOLBOX_HOME:-$HOME/Git/toolbox}/bin/with-secrets\" BREE_LLAMA_API_KEY -- printenv BREE_LLAMA_API_KEY",
      "compat": { "supportsDeveloperRole": false, "supportsReasoningEffort": false },
      "models": [
        {
          "id": "qwen4-35b-a3b",
          "name": "bree: Qwen4 35B",
          "reasoning": true,
          "thinkingLevelMap": { "minimal": null, "low": null, "medium": "medium", "high": null, "xhigh": null, "max": null },
          "samplingParamsByThinkingLevel": {
            "off": { "temperature": 0.7, "top_p": 0.8, "top_k": 20, "min_p": 0, "presence_penalty": 1.5 }
          },
          "contextWindow": 131072,
          "maxTokens": 32768,
          "input": ["text"],
          "cost": { "input": 0, "output": 0, "cacheRead": 0, "cacheWrite": 0 },
          "compat": { "thinkingFormat": "qwen-chat-template", "thinkingTokenBudgetField": "thinking_budget_tokens" }
        }
      ]
    },
    "dungeon": {
      "baseUrl": "http://100.103.22.125:8000/v1",
      "api": "openai-completions",
      "apiKey": "!\"${TOOLBOX_HOME:-$HOME/Git/toolbox}/bin/with-secrets\" OMLX_API_KEY -- printenv OMLX_API_KEY",
      "compat": { "supportsDeveloperRole": false, "supportsReasoningEffort": false },
      "models": [
        {
          "id": "Qwen4-35B-A3B-oQ3h-mtp:lab",
          "name": "dungeon: Qwen4 35B, slowest",
          "contextWindow": 65536,
          "maxTokens": 32768,
          "input": ["text", "image"],
          "cost": { "input": 0, "output": 0, "cacheRead": 0, "cacheWrite": 0 }
        }
      ]
    },
    "omlx": {
      "baseUrl": "http://127.0.0.1:8000/v1",
      "api": "openai-completions",
      "apiKey": "!/usr/bin/jq -r .auth.api_key \"$HOME/.omlx/settings.json\"",
      "compat": { "supportsDeveloperRole": false, "supportsReasoningEffort": false },
      "models": [
        {
          "id": "Qwen4-35B-A3B-oQ3h-mtp",
          "name": "local: Qwen4 35B",
          "reasoning": true,
          "thinkingLevelMap": { "minimal": null, "low": null, "medium": "medium", "high": null, "xhigh": null, "max": null },
          "samplingParamsByThinkingLevel": {
            "off": { "temperature": 0.7, "top_p": 0.8, "top_k": 20, "min_p": 0, "presence_penalty": 1.5 }
          },
          "contextWindow": 131072,
          "maxTokens": 32768,
          "input": ["text", "image"],
          "cost": { "input": 0, "output": 0, "cacheRead": 0, "cacheWrite": 0 },
          "compat": { "thinkingFormat": "qwen-chat-template" }
        },
        {
          "id": "gemma-4-26b-a4b-it-4bit",
          "name": "local: Gemma 4 26B, for writing",
          "contextWindow": 65536,
          "maxTokens": 32768,
          "input": ["text", "image"],
          "cost": { "input": 0, "output": 0, "cacheRead": 0, "cacheWrite": 0 }
        }
      ]
    }
  }
}
