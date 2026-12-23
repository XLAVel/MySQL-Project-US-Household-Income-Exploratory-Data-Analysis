# Automated Data Cleaning Project
# Keeps `ushouseholdincome_cleaned` up to date from the raw table `ushouseholdincome`:
#   1. a stored procedure that rebuilds the cleaned table
#   2. an event that runs the procedure every 30 days
#   3. a trigger that cleans and copies each new row as it is inserted
USE project;

# ALand and AWater must be BIGINT. Alaska alone has areas far above the INT limit
# of 2,147,483,647, and those rows are lost when the columns are INT.
CREATE TABLE IF NOT EXISTS `ushouseholdincome_cleaned` (
	  `row_id` int DEFAULT NULL,
	  `id` int DEFAULT NULL,
	  `State_Code` int DEFAULT NULL,
	  `State_Name` text,
	  `State_ab` text,
	  `County` text,
	  `City` text,
	  `Place` text,
	  `Type` text,
	  `Primary` text,
	  `Zip_Code` int DEFAULT NULL,
	  `Area_Code` int DEFAULT NULL,
	  `ALand` bigint DEFAULT NULL,
	  `AWater` bigint DEFAULT NULL,
	  `Lat` double DEFAULT NULL,
	  `Lon` double DEFAULT NULL,
	  `TimeStamp` TIMESTAMP NULL DEFAULT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;


# 1. STORED PROCEDURE
DROP PROCEDURE IF EXISTS Copy_and_Clean_Data;

DELIMITER $$
CREATE PROCEDURE Copy_and_Clean_Data()
BEGIN
# Start from an empty table so repeated runs do not pile up copies of the same rows
	TRUNCATE TABLE project.ushouseholdincome_cleaned;

# Copy data to new table
	INSERT INTO project.ushouseholdincome_cleaned
	SELECT *, CURRENT_TIMESTAMP
	FROM project.ushouseholdincome;

# Remove duplicates
	DELETE FROM project.ushouseholdincome_cleaned
	WHERE
		row_id IN (
		SELECT row_id
	FROM (
		SELECT row_id, id,
			ROW_NUMBER() OVER (
				PARTITION BY id
				ORDER BY row_id) AS row_num
		FROM
			project.ushouseholdincome_cleaned
	) duplicates
	WHERE
		row_num > 1
	);

# Fix typos and standardize the text columns
	UPDATE project.ushouseholdincome_cleaned
	SET State_Name = 'Georgia'
	WHERE State_Name = 'georia';

	UPDATE project.ushouseholdincome_cleaned
	SET State_Name = UPPER(State_Name),
		County = UPPER(County),
		City = UPPER(City),
		Place = UPPER(Place);

	UPDATE project.ushouseholdincome_cleaned
	SET `Type` = 'CDP'
	WHERE `Type` = 'CPD';

	UPDATE project.ushouseholdincome_cleaned
	SET `Type` = 'Borough'
	WHERE `Type` = 'Boroughs';
END $$
DELIMITER ;

CALL Copy_and_Clean_Data();


# 2. EVENT
# Needs the event scheduler: SET GLOBAL event_scheduler = ON;
# The procedure has just run above, so the first scheduled run is 30 days from now.
# For testing, change 30 DAY to 2 MINUTE on both lines.
DROP EVENT IF EXISTS run_data_cleaning;
CREATE EVENT run_data_cleaning
	ON SCHEDULE EVERY 30 DAY
	STARTS CURRENT_TIMESTAMP + INTERVAL 30 DAY
	DO CALL project.Copy_and_Clean_Data();


# 3. TRIGGER
# MySQL does not allow a trigger to call a procedure that commits (TRUNCATE does),
# so the trigger cleans and copies only the row that was just inserted.
DROP TRIGGER IF EXISTS Transfer_clean_data;

DELIMITER $$
CREATE TRIGGER Transfer_clean_data
	AFTER INSERT ON project.ushouseholdincome
	FOR EACH ROW
BEGIN
	IF NOT EXISTS (SELECT 1 FROM project.ushouseholdincome_cleaned WHERE id = NEW.id) THEN
		INSERT INTO project.ushouseholdincome_cleaned
		VALUES (
			NEW.row_id, NEW.id, NEW.State_Code,
			IF(NEW.State_Name = 'georia', 'GEORGIA', UPPER(NEW.State_Name)),
			NEW.State_ab, UPPER(NEW.County), UPPER(NEW.City), UPPER(NEW.Place),
			CASE NEW.`Type` WHEN 'CPD' THEN 'CDP' WHEN 'Boroughs' THEN 'Borough' ELSE NEW.`Type` END,
			NEW.`Primary`, NEW.Zip_Code, NEW.Area_Code, NEW.ALand, NEW.AWater,
			NEW.Lat, NEW.Lon, CURRENT_TIMESTAMP
		);
	END IF;
END $$
DELIMITER ;


# CHECKS
# Duplicates left in the cleaned table (should return no rows)
SELECT row_id, id, row_num
FROM (
	SELECT row_id, id,
		ROW_NUMBER() OVER (
			PARTITION BY id
			ORDER BY id) AS row_num
	FROM
		ushouseholdincome_cleaned
) duplicates
WHERE
	row_num > 1;

# Row counts before and after cleaning
SELECT COUNT(row_id)
FROM ushouseholdincome;

SELECT COUNT(row_id)
FROM ushouseholdincome_cleaned;

# State names before and after cleaning
SELECT State_Name, COUNT(State_Name)
FROM ushouseholdincome
GROUP BY State_Name;

SELECT State_Name, COUNT(State_Name)
FROM ushouseholdincome_cleaned
GROUP BY State_Name;
