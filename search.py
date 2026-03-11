from qdrant_client import QdrantClient
from qdrant_client.models import VectorParams, Distance, Filter, FieldCondition, MatchValue
from sentence_transformers import SentenceTransformer
import ollama

client = QdrantClient("localhost", port=6333)
model = SentenceTransformer('all-MiniLM-L6-v2')

COLLECTION_NAME = "enterprise_retail"

# Recreate collection
if client.collection_exists(COLLECTION_NAME):
    client.delete_collection(COLLECTION_NAME)
client.create_collection(
    collection_name=COLLECTION_NAME,
    vectors_config=VectorParams(size=384, distance=Distance.COSINE),
)

# Extended data with metadata (Payload)
products = [
    {"id": 1, "name": "Nike Air", "category": "shoes", "price": 12000, "desc": "Running sneakers"},
    {"id": 2, "name": "Winter boots", "category": "shoes", "price": 8000, "desc": "Warm footwear"},
    {"id": 3, "name": "Noname T-shirt", "category": "apparel", "price": 3000, "desc": "Sleepwear"},
    {"id": 4, "name": "Adidas T-shirt", "category": "apparel", "price": 3000, "desc": "Fitness clothing"},
]

# Upload
for p in products:
    client.upsert(
        collection_name=COLLECTION_NAME,
        points=[{
            "id": p["id"],
            "vector": model.encode(p["desc"]).tolist(),
            "payload": p
        }]
    )

# COMPLEX QUERY: Semantic search + Category filter
query_text = "something sporty"
query_vector = model.encode(query_text).tolist()

results = client.query_points(
    collection_name=COLLECTION_NAME,
    query=query_vector,
    query_filter=Filter(
        must=[
            FieldCondition(key="category", match=MatchValue(value="apparel"))
        ]
    ),
    limit=1
).points

print(f"Result with filter [apparel]: {results[0].payload['name']}")

# RAG: feed retrieved context to local LLM
context = "\n".join([f"- {r.payload['name']}: {r.payload['desc']}" for r in results])
response = ollama.chat(
    model="gemma3:1b",
    messages=[
        {"role": "system", "content": (
            "You are a friendly and knowledgeable shop assistant. "
            "Recommend products naturally and conversationally, as if chatting with a customer in a store. "
            "Only recommend products from the provided context. Keep it brief — 2-3 sentences."
        )},
        {"role": "user", "content": f"A customer is looking for: {query_text}\n\nAvailable products:\n{context}"},
    ]
)
print(f"\nLLM answer: {response['message']['content']}")