-- =============================================================
--  HerbRx · db/parts/00_create.sql
--  建库（每个环境只跑一次；重建时它会把库清空）
--  负责人：刘宇航（合并）
-- =============================================================
DROP DATABASE IF EXISTS herb_rx;
CREATE DATABASE herb_rx DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;
USE herb_rx;
