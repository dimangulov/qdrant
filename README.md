# Qdrant Semantic Search with RAG

A semantic product search engine using Qdrant (vector database), SentenceTransformers (embeddings), and Ollama (local LLM) for Retrieval-Augmented Generation.

---

## How It Works

```
Product descriptions
        ↓
[SentenceTransformer] encodes text → 384-dim float vectors
        ↓
[Qdrant] stores vectors + metadata, builds HNSW index
        ↓
User query → encode → find nearest vectors (cosine similarity) + filter by metadata
        ↓
[Ollama / gemma3:1b] receives retrieved results as context → generates answer
```

### Key concepts

- **Semantic search** — matches meaning, not keywords. `"something sporty"` finds `"Fitness clothing"` even with zero words in common.
- **Vector** — a list of 384 numbers representing the "meaning" of a text, produced by the embedding model.
- **Cosine similarity** — measures the angle between two vectors. Smaller angle = more similar meaning.
- **HNSW index** — the graph structure Qdrant builds internally to find nearest vectors fast (no GPU needed).
- **Payload** — structured metadata (name, category, price) stored alongside each vector, used for filtering.
- **RAG** — instead of relying on an LLM's training data, we retrieve relevant context from Qdrant and inject it into the prompt.

---

## Prerequisites

| Tool | Purpose | Notes |
|---|---|---|
| Python 3.10+ | Runtime | |
| Docker | Run Qdrant server | Or use Qdrant binary directly |
| Ollama | Run local LLM | Windows installer available |

---

## Setup

### 1. Start Qdrant

```powershell
docker run -p 6333:6333 -p 6334:6334 `
    -v "${PWD}/qdrant_storage:/qdrant/storage:z" `
    qdrant/qdrant
```

Qdrant dashboard: http://localhost:6333/dashboard

### 2. Create and activate a virtual environment

```powershell
python -m venv --without-pip venv
.\venv\Scripts\Activate.ps1
python -m ensurepip --upgrade
```

> **Note:** Use `--without-pip` to avoid a known hang in Python 3.12's `ensurepip` during venv creation. Bootstrap pip separately afterward.

### 3. Install Python dependencies

```powershell
C:\w\qdrant\venv\Scripts\pip.exe install qdrant-client sentence-transformers ollama
```

### 4. Install Ollama and pull the LLM

Install Ollama (Windows):
```powershell
irm https://ollama.com/install.ps1 | iex
```

Pull the model (~800 MB, downloaded once):
```powershell
ollama pull gemma3:1b
```

Ollama runs as a background service on `localhost:11434` after installation.

---

## Running

```powershell
python .\search.py
```

Expected output:
```
Result with filter [apparel]: Adidas T-shirt

LLM answer: Based on the provided context, the Adidas T-shirt is a great sporty option...
```

---

## Project Structure

```
qdrant/
├── search.py          # Main script
├── qdrant_storage/    # Qdrant persisted data (collections, vectors)
└── venv/              # Python virtual environment
```

---

## How `search.py` Works Step by Step

### 1. Connect to Qdrant and load the embedding model
```python
client = QdrantClient("localhost", port=6333)
model = SentenceTransformer('all-MiniLM-L6-v2')
```
`all-MiniLM-L6-v2` is a 22M-parameter BERT model that produces 384-dimensional vectors. Downloaded from HuggingFace on first run and cached locally.

### 2. Create the collection
```python
client.create_collection(
    collection_name=COLLECTION_NAME,
    vectors_config=VectorParams(size=384, distance=Distance.COSINE),
)
```
A collection is like a table — it holds vectors of a fixed dimension (`384`) and uses cosine distance to compare them.

### 3. Index products
```python
client.upsert(points=[{
    "id": p["id"],
    "vector": model.encode(p["desc"]).tolist(),
    "payload": p
}])
```
Each product's `desc` field is encoded into a vector and stored with its full metadata as payload.

### 4. Semantic search with metadata filter
```python
results = client.query_points(
    query=model.encode("something sporty").tolist(),
    query_filter=Filter(must=[FieldCondition(key="category", match=MatchValue(value="apparel"))]),
    limit=1
)
```
Qdrant finds the vector nearest to the query *within* the `apparel` category only.

### 5. RAG — pass results to local LLM
```python
response = ollama.chat(
    model="gemma3:1b",
    messages=[
        {"role": "system", "content": "Answer based only on the provided product context."},
        {"role": "user", "content": f"Context:\n{context}\n\nQuestion: {query_text}"},
    ]
)
```
The retrieved product data is injected into the prompt as context. The LLM generates a natural language answer grounded in that data — not from its training weights.

---

## Swapping the Embedding Model

If you change the model, update `size` in `VectorParams` to match:

| Model | Dims | Speed | Quality |
|---|---|---|---|
| `all-MiniLM-L6-v2` | 384 | Fast | Good (default) |
| `all-MiniLM-L12-v2` | 384 | Medium | Better |
| `all-mpnet-base-v2` | 768 | Slow | Best |
| `paraphrase-multilingual-MiniLM-L12-v2` | 384 | Fast | Good + multilingual |

## Swapping the LLM

Change the `model` parameter in `ollama.chat()` and pull the new model:

| Model | Size | Notes |
|---|---|---|
| `gemma3:1b` | ~0.8 GB | Default, fast |
| `phi3:mini` | ~2.3 GB | Best quality/size ratio |
| `llama3.2:1b` | ~1.3 GB | Meta |
| `tinyllama` | ~0.6 GB | Smallest |

```powershell
ollama pull phi3:mini
```
