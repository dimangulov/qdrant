workspace "AI Retail Platform" "Architecture for personalized commerce" {

    model {
        customer = person "Customer" "A retail shopper."
        
        enterprise = softwareSystem "Retail Ecosystem" "Handles AI-driven commerce." {
            commerceApp = container "Commerce Engine" "Laravel/PHP" "Orders and Catalog."
            aiAgent = container "AI Orchestrator" "Python/LangChain" "RAG and Tool use."
            vectorDb = container "Vector Database" "Qdrant" "Product embeddings." "Database"
            featureStore = container "Feature Store" "Redis" "Real-time user features." "Database"
        }

        # External Systems
        crm = softwareSystem "CRM" "Customer Management System." "Existing System"

        # Relationships
        customer -> aiAgent "Asks for product advice" "HTTPS/JSON"
        aiAgent -> vectorDb "Semantic Search" "gRPC"
        aiAgent -> featureStore "Retrieves user preferences" "Redis Protocol"
        aiAgent -> commerceApp "Checks real-time availability" "REST"
        featureStore -> crm "Syncs historical data" "Batch"
    }

    views {
        systemContext enterprise "Context" {
            include *
            autolayout lr
        }

        container enterprise "Containers" {
            include *
            autolayout lr
        }

        styles {
            element "Database" {
                shape Cylinder
                background #2d3436
                color #ffffff
            }
            element "Existing System" {
                background #999999
                color #ffffff
            }
        }
    }
}