CREATE TABLE IF NOT EXISTS gangs (
    id INT NOT NULL AUTO_INCREMENT,
    name VARCHAR(60) NOT NULL,
    boss_identifier VARCHAR(80) NOT NULL,
    boss_user_id INT DEFAULT NULL,
    boss_name VARCHAR(80) DEFAULT NULL,
    locations LONGTEXT DEFAULT NULL,
    ranks LONGTEXT DEFAULT NULL,
    fund INT NOT NULL DEFAULT 0,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    KEY idx_boss_identifier (boss_identifier)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS gang_members (
    id INT NOT NULL AUTO_INCREMENT,
    gang_id INT NOT NULL,
    identifier VARCHAR(80) NOT NULL,
    user_id INT DEFAULT NULL,
    player_name VARCHAR(80) DEFAULT NULL,
    gang_rank VARCHAR(40) NOT NULL DEFAULT '1',
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    UNIQUE KEY idx_gang_member (gang_id, identifier),
    KEY idx_member_identifier (identifier)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS gang_outfits (
    id INT NOT NULL AUTO_INCREMENT,
    gang_id INT NOT NULL,
    rank_name VARCHAR(40) NOT NULL DEFAULT '',
    data LONGTEXT DEFAULT NULL,
    PRIMARY KEY (id),
    UNIQUE KEY idx_gang_outfit (gang_id, rank_name),
    KEY idx_outfits_gang (gang_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS gang_vehicles (
    id INT NOT NULL AUTO_INCREMENT,
    gang_id INT NOT NULL,
    plate VARCHAR(16) NOT NULL,
    model BIGINT NOT NULL DEFAULT 0,
    label VARCHAR(64) DEFAULT NULL,
    props LONGTEXT DEFAULT NULL,
    `stored` TINYINT NOT NULL DEFAULT 1,
    PRIMARY KEY (id),
    UNIQUE KEY idx_gang_plate (gang_id, plate),
    KEY idx_vehicles_gang (gang_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
