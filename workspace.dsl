workspace "Qdrant Tool-Calling Search" "Semantic product search using Qdrant as an LLM tool" {

    model {
        customer = person "Customer" "Asks natural-language product questions"

        system = softwareSystem "Product Search System" "Agentic semantic search with tool calling" {

            app = container "search.py" "Python agent that orchestrates the tool-calling loop" "Python 3.10+" {
                agentLoop  = component "Agent Loop"        "Iterates until the LLM stops requesting tools"
                toolDef    = component "Tool Definition"   "JSON schema describing search_products to the LLM"
                toolImpl   = component "search_products()" "Encodes query, calls Qdrant, returns payloads"
                embedder   = component "SentenceTransformer" "Encodes text to 384-dim vectors (all-MiniLM-L6-v2)"
            }

            qdrant = container "Qdrant" "Stores product vectors and metadata, answers nearest-neighbour queries" "Docker / qdrant/qdrant" {
                collection = component "enterprise_retail" "Collection: 384-dim cosine vectors + payload (name, category, price, desc)"
            }

            ollama = container "Ollama" "Serves the local LLM over HTTP on localhost:11434" "Ollama service" {
                llm = component "llama3.2:3b" "Decides when to call tools and generates the final answer"
            }
        }

        # relationships
        customer   -> agentLoop  "Sends message"
        agentLoop  -> llm        "chat() with tools= schema"        "HTTP / ollama Python SDK"
        llm        -> agentLoop  "Returns tool_call request"
        agentLoop  -> toolImpl   "Dispatches tool call"
        toolImpl   -> embedder   "Encodes query string"             "in-process"
        toolImpl   -> collection "query_points() vector search"     "HTTP :6333 / qdrant-client"
        collection -> toolImpl   "Returns scored payloads"
        toolImpl   -> agentLoop  "Returns JSON product list"
        agentLoop  -> llm        "Appends tool result, re-prompts"  "HTTP / ollama Python SDK"
        llm        -> agentLoop  "Returns final text answer"
        agentLoop  -> customer   "Prints answer"
    }

    views {

        systemContext system "SystemContext" {
            include *
            autolayout lr
            title "System Context — Product Search System"
        }

        container system "Containers" {
            include *
            autolayout lr
            title "Containers — Product Search System"
        }

        component app "Components" {
            include *
            autolayout lr
            title "Components — search.py"
        }

        dynamic app "ToolCallingFlow" "Single turn: customer asks a question, LLM calls the Qdrant tool, answers" {
            customer   -> agentLoop  "1. send message"
            agentLoop  -> llm        "2. chat(messages, tools)"
            llm        -> agentLoop  "3. tool_call: search_products(query, category?)"
            agentLoop  -> toolImpl   "4. dispatch tool"
            toolImpl   -> embedder   "5. encode(query)"
            toolImpl   -> collection "6. query_points(vector, filter?)"
            collection -> toolImpl   "7. scored payloads"
            toolImpl   -> agentLoop  "8. JSON results"
            agentLoop  -> llm        "9. chat(messages + tool result)"
            llm        -> agentLoop  "10. final answer text"
            agentLoop  -> customer   "11. print answer"
            autolayout lr
            title "Dynamic — Tool-Calling Flow"
        }

        theme default
    }

}
