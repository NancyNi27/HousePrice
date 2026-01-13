/*
============================================================
Script: 01_CreateDatabase.sql
Author: Nancy
Date: 2026-01-08
Purpose: Initialise Omexom_Property data warehouse
============================================================
*/

USE master;
GO

-- Drop database if exists
IF EXISTS (SELECT 1 FROM sys.databases WHERE name = 'Omexom_Property')
BEGIN
    ALTER DATABASE Omexom_Property SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE Omexom_Property;
END
GO

-- Create database
CREATE DATABASE Omexom_Property;
GO

USE Omexom_Property;
GO

-- Medallion schemas
CREATE SCHEMA Bronze AUTHORIZATION dbo;
GO
CREATE SCHEMA Silver AUTHORIZATION dbo;
GO
CREATE SCHEMA Gold AUTHORIZATION dbo;
GO

-- Audit schema
CREATE SCHEMA Audit AUTHORIZATION dbo;
GO

-- ETL logging table
CREATE TABLE Audit.ETLLog (
    LogID          INT IDENTITY(1,1) PRIMARY KEY,
    SchemaName     VARCHAR(50),
    TableName      VARCHAR(100),
    ProcedureName  VARCHAR(100),
    StartTime      DATETIME,
    EndTime        DATETIME,
    RowsAffected   INT,
    Status         VARCHAR(20),
    ErrorMessage   VARCHAR(MAX),
    CreatedDate    DATETIME DEFAULT GETDATE()
);
GO

-- Database description
EXEC sp_addextendedproperty
    @name  = 'MS_Description',
    @value = 'Omexom Property Data Warehouse - Data Engineering Practical Assessment',
    @level0type = NULL;
GO

PRINT 'Database Omexom_Property initialised successfully.';
PRINT 'Schemas: Bronze, Silver, Gold, Audit';
GO
