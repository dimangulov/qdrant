import json
from qdrant_client import QdrantClient
from qdrant_client.models import VectorParams, Distance, Filter, FieldCondition, MatchValue
from sentence_transformers import SentenceTransformer
import ollama

client = QdrantClient("localhost", port=6333)
embed_model = SentenceTransformer('all-MiniLM-L6-v2')

COLLECTION_NAME = "enterprise_retail"

# ── Seed the collection ────────────────────────────────────────────────────────

if client.collection_exists(COLLECTION_NAME):
    client.delete_collection(COLLECTION_NAME)
client.create_collection(
    collection_name=COLLECTION_NAME,
    vectors_config=VectorParams(size=384, distance=Distance.COSINE),
)

products = [
    {"id": 1, "name": "Nike Air",       "category": "shoes",   "price": 12000, "desc": "Running sneakers"},
    {"id": 2, "name": "Winter boots",   "category": "shoes",   "price": 8000,  "desc": "Warm footwear"},
    {"id": 3, "name": "Noname T-shirt", "category": "apparel", "price": 3000,  "desc": "Sleepwear"},
    {"id": 4, "name": "Adidas T-shirt", "category": "apparel", "price": 3000,  "desc": "Fitness clothing"},
]

for p in products:
    client.upsert(
        collection_name=COLLECTION_NAME,
        points=[{
            "id": p["id"],
            "vector": embed_model.encode(p["desc"]).tolist(),
            "payload": p,
        }],
    )

print("Collection seeded.\n")

# ── Tool definition ────────────────────────────────────────────────────────────

TOOLS = [
    {
        "type": "function",
        "function": {
            "name": "search_products",
            "description": (
                "Search the product catalogue using a natural-language query. "
                "Optionally filter by category ('shoes' or 'apparel'). "
                "Returns the top matching products with name, category, price and description."
            ),
            "parameters": {
                "type": "object",
                "properties": {
                    "query": {
                        "type": "string",
                        "description": "Natural-language description of what the customer is looking for.",
                    },
                    "category": {
                        "type": "string",
                        "description": "Optional category filter: 'shoes' or 'apparel'.",
                    },
                    "limit": {
                        "type": "integer",
                        "description": "Maximum number of results to return (default 3).",
                    },
                },
                "required": ["query"],
            },
        },
    }
]


def search_products(query: str, category: str | None = None, limit: int = 3) -> list[dict]:
    """Execute a semantic Qdrant search and return matching product payloads."""
    query_vector = embed_model.encode(query).tolist()

    qdrant_filter = None
    if category:
        qdrant_filter = Filter(
            must=[FieldCondition(key="category", match=MatchValue(value=category))]
        )

    hits = client.query_points(
        collection_name=COLLECTION_NAME,
        query=query_vector,
        query_filter=qdrant_filter,
        limit=limit,
    ).points

    return [h.payload for h in hits]


def dispatch_tool(name: str, args: dict):
    """Route a tool call from the LLM to the correct Python function."""
    if name == "search_products":
        return search_products(**args)
    raise ValueError(f"Unknown tool: {name}")


# ── Agentic loop ───────────────────────────────────────────────────────────────

SYSTEM_PROMPT = (
    "You are a friendly shop assistant. "
    "Use the search_products tool to look up products whenever a customer asks for a recommendation. "
    "Always search before answering — never make up products. "
    "Keep your final reply brief and conversational."
)

LLM_MODEL = "llama3.2:3b"

def chat(user_message: str) -> str:
    messages = [
        {"role": "system", "content": SYSTEM_PROMPT},
        {"role": "user",   "content": user_message},
    ]

    while True:
        response = ollama.chat(model=LLM_MODEL, messages=messages, tools=TOOLS)
        msg = response["message"]
        messages.append(msg)

        # If no tool calls, the LLM has produced its final answer
        if not msg.get("tool_calls"):
            return msg["content"]

        # Execute each requested tool and feed results back
        for call in msg["tool_calls"]:
            fn_name = call["function"]["name"]
            fn_args = call["function"]["arguments"]
            if isinstance(fn_args, str):
                fn_args = json.loads(fn_args)

            print(f"  [tool] {fn_name}({fn_args})")
            result = dispatch_tool(fn_name, fn_args)

            messages.append({
                "role":    "tool",
                "name":    fn_name,
                "content": json.dumps(result),
            })


# ── Demo ───────────────────────────────────────────────────────────────────────

queries = [
    "I need something sporty to work out in",
    "what shoes do you have for winter?",
]

for q in queries:
    print(f"Customer: {q}")
    answer = chat(q)
    print(f"Assistant: {answer}\n")