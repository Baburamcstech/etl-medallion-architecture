# Medallion Data Pipeline

## Overview

A robust data pipeline implementation using the medallion architecture pattern (also known as multi-hop architecture) to process, transform, and manage data across bronze, silver, and gold layers. This project implements both SCD Type 1 and Type 2 for effective historical data management.

## 🏗️ Architecture

The pipeline follows a three-layer medallion architecture:

- **Bronze Layer**: Raw data ingestion from source systems (CRM and ERP)
- **Silver Layer**: Cleaned, conformed, and standardized data
- **Gold Layer**: Business-level aggregates and derived tables

![Data Architecture](docs/data_architecture.png)

## 📂 Project Structure

```text
├── datasets/
│   ├── source_crm/         # Customer and product information
│   └── source_erp/         # Location and category data
├── docs/                   # Documentation and diagrams
├── scripts/
│   ├── init_database.sql   # Database initialization
│   ├── bronze/            # Bronze layer ETL processes
│   ├── silver/            # Silver layer transformations
│   └── gold/              # Gold layer aggregations
└── utility/               # ETL control procedures
```

## 🔧 Setup and Installation

1. Clone the repository:

   ```bash
   git clone https://github.com/Baburamcstech/etl-medallion-architecture.git
   cd medallion-data-pipeline
   ```

2. Initialize the database:

   ```sql
   mysql -u your_username -p < scripts/init_database.sql
   ```

## 🚀 Features

- **Multi-layer Data Processing**: Implements bronze, silver, and gold layer transformations
- **Data Versioning**:
  - SCD Type 1: For current-state data management
  - SCD Type 2: For historical tracking of changes
- **Automated ETL Processes**: Stored procedures for each layer
- **Data Quality Checks**: Built-in validation at each transformation stage
- **Incremental Loading**: Efficient delta load processes in silver and gold layers

## 📚 Documentation

- [Data Catalog](docs/data_catalog.md)
- [Naming Conventions](docs/naming_conventions.md)
- [Data Flow Documentation](docs/data_flow.png)
- [ETL Process](docs/ETL.png)

## 🔄 Data Flow

1. **Bronze Layer**:
   - Raw data ingestion from CRM and ERP systems
   - Minimal transformations
   - Source system audit fields preserved

2. **Silver Layer**:
   - Data cleansing and standardization
   - Implementation of SCD Types 1 & 2
   - Business rules application
   - Data quality validation

3. **Gold Layer**:
   - Business-level aggregations
   - Derived calculations
   - Ready-to-consume analytical views

## 💻 Technology Stack

- Database: MySQL
- ETL Processing: SQL Stored Procedures
- Data Quality: Custom validation procedures
- Version Control: Git

## 🛠️ Maintenance

Regular maintenance tasks:

1. Monitor ETL control logs
2. Review data quality metrics
3. Update business rules as needed
4. Optimize stored procedures periodically

## 🤝 Contributing

1. Fork the repository
2. Create your feature branch (`git checkout -b feature/AmazingFeature`)
3. Commit your changes (`git commit -m 'Add some AmazingFeature'`)
4. Push to the branch (`git push origin feature/AmazingFeature`)
5. Open a Pull Request

## 📄 License

This project is licensed under the MIT License - see the LICENSE file for details

## 👤 Author

Baburamcstech

---
For detailed technical documentation, please refer to the [docs](./docs) directory.
