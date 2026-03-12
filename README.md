# Qdrant Semantic Search with Tool-Calling

A semantic product search engine using Qdrant (vector database), SentenceTransformers (embeddings), and Ollama (local LLM). Qdrant is exposed as a **tool** — the LLM decides when to call it and what to search for.

---

## How It Works

```
Product descriptions
        ↓
[SentenceTransformer] encodes text → 384-dim float vectors
        ↓
[Qdrant] stores vectors + metadata, builds HNSW index
        ↓
Customer message → [Ollama / llama3.2:3b] decides to call search_products tool
        ↓
[search_products] encodes query → Qdrant vector search (+ optional filter)
        ↓
Tool results returned to LLM → natural language answer
```

### Key concepts

- **Semantic search** — matches meaning, not keywords. `"something sporty"` finds `"Fitness clothing"` even with zero words in common.
- **Vector** — a list of 384 numbers representing the "meaning" of a text, produced by the embedding model.
- **Cosine similarity** — measures the angle between two vectors. Smaller angle = more similar meaning.
- **HNSW index** — the graph structure Qdrant builds internally to find nearest vectors fast (no GPU needed).
- **Payload** — structured metadata (name, category, price) stored alongside each vector, used for filtering.
- **RAG** — instead of relying on an LLM's training data, we retrieve relevant context from Qdrant and inject it into the prompt.
- **Tool calling** — instead of hard-coding when to search, the LLM autonomously decides to invoke `search_products`, what query to use, and whether to filter by category.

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

Pull the model (~2 GB, downloaded once):
```powershell
ollama pull llama3.2:3b
```

> **Note:** `llama3.2:3b` is required — `gemma3:1b` does not support tool calling (returns HTTP 400).

Ollama runs as a background service on `localhost:11434` after installation.

---

## Running

```powershell
python .\search.py
```

Expected output:
```
Collection seeded.

Customer: I need something sporty to work out in
  [tool] search_products({'query': 'sporty workout clothing', 'category': 'apparel'})
Assistant: The Adidas T-shirt would be a great pick — it's designed for fitness and...

Customer: what shoes do you have for winter?
  [tool] search_products({'query': 'warm winter shoes'})
Assistant: We have the Winter boots, perfect for keeping your feet warm...
```

The `[tool]` lines show the LLM autonomously choosing the query and filters.

---

## Project Structure

```
qdrant/
├── search.py          # Main script
├── workspace.dsl      # Structurizr C4 architecture diagrams
├── qdrant_storage/    # Qdrant persisted data (collections, vectors)
└── venv/              # Python virtual environment
```

---

## Architecture Diagrams

The file [workspace.dsl](workspace.dsl) contains four C4 views (System Context, Containers, Components, Dynamic flow) in Structurizr DSL format.

### Option 1 — VS Code extension (recommended)

1. Open the Extensions panel (`Ctrl+Shift+X`)
2. Search for **Structurizr** and install the extension by *Simon Brown* (identifier: `systemsarchitect.structurizr`)
3. Open `workspace.dsl` — syntax highlighting is applied automatically
4. Open the Command Palette (`Ctrl+Shift+P`) and run **Structurizr: Open Preview** to see a live diagram preview alongside the DSL

### Option 2 — Local Docker renderer

```powershell
docker run -it --rm -p 8080:8080 `
    -v "${PWD}:/usr/local/structurizr" `
    structurizr/lite
```

Then open **http://localhost:8080** — all views are available in the sidebar and update live as you edit `workspace.dsl`.

### Option 3 — Browser (no install)

1. Open [https://playground.structurizr.com](https://playground.structurizr.com)
2. Replace the example DSL in the left panel with the full contents of `workspace.dsl`
3. Press `Ctrl+Enter` or click the play button to render — use the view dropdown to switch between the four diagrams

> **Note:** The playground may reject DSL with unsupported features. If you see an error, try removing the `dynamic` view block as it requires a paid plan.

---

## How `search.py` Works Step by Step

### 1. Connect to Qdrant and load the embedding model
```python
client = QdrantClient("localhost", port=6333)
embed_model = SentenceTransformer('all-MiniLM-L6-v2')
```
`all-MiniLM-L6-v2` is a 22M-parameter BERT model that produces 384-dimensional vectors. Downloaded from HuggingFace on first run and cached locally.

### 2. Create the collection and index products
```python
client.create_collection(
    collection_name=COLLECTION_NAME,
    vectors_config=VectorParams(size=384, distance=Distance.COSINE),
)
client.upsert(points=[{
    "id": p["id"],
    "vector": embed_model.encode(p["desc"]).tolist(),
    "payload": p
}])
```
Each product's `desc` is encoded into a 384-dim vector and stored with its full metadata as payload.

### 3. Define the tool schema
```python
TOOLS = [{
    "type": "function",
    "function": {
        "name": "search_products",
        "description": "Search the product catalogue using a natural-language query...",
        "parameters": {
            "properties": {
                "query":    {"type": "string"},
                "category": {"type": "string"},   # optional filter
                "limit":    {"type": "integer"},
            }
        }
    }
}]
```
This JSON schema is passed to the LLM so it knows the tool exists and what arguments it accepts.

### 4. Implement the tool
```python
def search_products(query, category=None, limit=3):
    query_vector = embed_model.encode(query).tolist()
    hits = client.query_points(
        query=query_vector,
        query_filter=Filter(must=[FieldCondition(key="category", match=MatchValue(value=category))]) if category else None,
        limit=limit,
    ).points
    return [h.payload for h in hits]
```
The actual Qdrant semantic search. Encodes the LLM's query string and returns matching product payloads.

### 5. Agentic loop
```python
while True:
    response = ollama.chat(model=LLM_MODEL, messages=messages, tools=TOOLS)
    if not response["message"].get("tool_calls"):
        return response["message"]["content"]   # final answer
    for call in response["message"]["tool_calls"]:
        result = dispatch_tool(call["function"]["name"], call["function"]["arguments"])
        messages.append({"role": "tool", "content": json.dumps(result)})
```
The loop runs until the LLM stops requesting tools. On each turn the LLM either calls a tool (with its own choice of query/filters) or produces a final answer.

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

Change `LLM_MODEL` in `search.py` and pull the new model. The model **must support tool calling**:

| Model | Size | Notes |
|---|---|---|
| `llama3.2:3b` | ~2 GB | Default |
| `llama3.2:1b` | ~1.3 GB | Smallest with tool support |
| `qwen2.5:3b` | ~2 GB | Good alternative |
| `mistral:7b` | ~4.1 GB | Higher quality |

```powershell
ollama pull llama3.2:1b
```

> Models that do **not** support tools (e.g. `gemma3:1b`, `tinyllama`) will return HTTP 400.
