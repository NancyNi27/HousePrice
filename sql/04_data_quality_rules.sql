--Record the fail silvre-layer validation are not discarded
USE Omexom_Property;
GO

IF OBJECT_ID('Audit.DataQualityIssues', 'U') IS NOT NULL
    DROP TABLE Audit.DataQualityIssues;
GO

CREATE TABLE Audit.DataQualityIssues (
    DQIssueID     INT IDENTITY(1,1) PRIMARY KEY,
    SourceTable   VARCHAR(100) NOT NULL,      -- Bronze.RawHousePrice
    property_id   VARCHAR(50)  NULL,
    [month]       VARCHAR(50)  NULL,
    price         VARCHAR(50)  NULL,
    bedrooms      VARCHAR(50)  NULL,
    IssueType     VARCHAR(50)  NOT NULL,      -- InvalidMonth / InvalidPrice / InvalidBedrooms / InvalidPropertyID
    IssueDetail   VARCHAR(255) NULL,
    LoadDate      DATETIME     NOT NULL DEFAULT GETDATE()
);
GO

PRINT 'Audit.DataQualityIssues created.';
GO
