# Retail E-Commerce SQL Analysis

A collection of analytical SQL queries written against a retail e-commerce transactional database (PostgreSQL). The queries demonstrate data preparation, aggregation, window functions, and business-oriented analysis across orders, products, customers, and returns.

## Database

The underlying database contains 12 tables spanning the full lifecycle of an e-commerce transaction — orders, line items, products (with a category/subcategory hierarchy), customers, ratings, campaigns, discounts, payments, suppliers, and returns.

## Queries

| # | Query | Description |
|---|-------|-------------|
| 1 | **Order-Level Summary** | One row per order with customer details, gross/net sales, refund totals, and payment method |
| 2 | **Order Item-Level Detail** | One row per line item with product hierarchy, pricing, a running index, all-time & annual subcategory/category sales, and the customer's latest rating |
| 3a | **YoY Category Sales Growth** | Net sales by category per year with year-over-year growth % and market share |
| 3b | **Subcategory Rating & Refund Rankings** | Subcategories ranked by average customer rating alongside total refund value |
| 3c | **Co-Purchased Subcategory Pairs** | Top 50 subcategory pairs most frequently bought together in the same order |
| 3d | **Subcategory Refund Rate** | Subcategories ranked by refund rate (refund value as a % of net sales) |

## Tech

- **Database:** PostgreSQL
- **Key SQL features used:** CTEs, window functions (`ROW_NUMBER`, `LAG`, `RANK`), `DISTINCT ON`, conditional aggregation, `COALESCE` / `NULLIF`
