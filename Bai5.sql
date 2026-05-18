USE rikkeiclinicdb;

DELIMITER //

CREATE PROCEDURE FindAvailableBed(
    IN p_dept_id INT,
    OUT p_bed_id INT
)
BEGIN
    -- Tìm giường đầu tiên còn trống (patient_id IS NULL) thuộc khoa yêu cầu
    SELECT bed_id INTO p_bed_id
    FROM Beds
    WHERE dept_id = p_dept_id AND patient_id IS NULL
    LIMIT 1;
    -- Nếu không tìm thấy, MySQL tự gán v_found_bed_id = NULL
END //

DELIMITER ;

DELIMITER //

CREATE PROCEDURE EmergencyAdmitPatient(
    IN p_patient_id INT,
    IN p_doctor_id INT,
    IN p_appointment_date DATETIME,
    IN p_dept_id INT,
    OUT p_message VARCHAR(255)
)
BEGIN
    -- Biến cục bộ hứng kết quả từ procedure phụ
    DECLARE v_found_bed_id INT DEFAULT NULL;
    DECLARE v_is_admitted INT DEFAULT 0;
    DECLARE v_next_appointment_id INT;

    -- Bộ bẫy lỗi hệ thống (Tình huống mạng chập chờn, sập nguồn ngầm)
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        SET p_message = 'Rejected: System error occurred during emergency admission.';
        ROLLBACK;
    END;

    START TRANSACTION;

    -- CHỐT KIỂM TRA 1: Kiểm tra bệnh nhân có đang nội trú ở bất kỳ khoa nào không
    SELECT COUNT(*) INTO v_is_admitted
    FROM Beds
    WHERE patient_id = p_patient_id;

    IF v_is_admitted > 0 THEN
        SET p_message = 'Rejected: Patient is currently admitted in another department.';
        ROLLBACK;
    ELSE
        -- GỌI MODULE PHỤ: Dò tìm giường trống thông qua cơ chế tham số OUT
        CALL FindAvailableBed(p_dept_id, v_found_bed_id);

        -- CHỐT KIỂM TRA 2: Kiểm tra kết quả trả về từ Module phụ
        IF v_found_bed_id IS NULL THEN
            SET p_message = 'Rejected: Selected department is out of available beds or does not exist.';
            ROLLBACK;
        ELSE
            -- Tự động sinh ID mới cho Lịch khám (Tương đương cơ chế tự tăng thủ công)
            SELECT IFNULL(MAX(appointment_id), 0) + 1 INTO v_next_appointment_id FROM Appointments;

            -- THAO TÁC 1: Tạo lịch khám mới
            INSERT INTO Appointments (appointment_id, patient_id, doctor_id, appointment_date, status)
            VALUES (v_next_appointment_id, p_patient_id, p_doctor_id, p_appointment_date, 'Pending');

            -- THAO TÁC 2: Gán giường bệnh trống vừa tìm được cho bệnh nhân
            UPDATE Beds
            SET patient_id = p_patient_id
            WHERE bed_id = v_found_bed_id;

            -- MỐC XÁC NHẬN GIAO DỊCH THÀNH CÔNG KHỐI THỐNG NHẤT
            SET p_message = CONCAT('Success: Patient admitted successfully to Bed ID ', v_found_bed_id);
            COMMIT;
        END IF;
    END IF;
END //

DELIMITER ;

CALL EmergencyAdmitPatient(3, 101, NOW(), 2, @response1);
SELECT @response1 AS 'Kết quả 1';

-- Kiểm chứng đồng bộ: Lịch khám mới được tạo và giường 201 không còn trống
SELECT * FROM Appointments WHERE patient_id = 3;
SELECT * FROM Beds WHERE bed_id = 201;

-- Thử cho Bệnh nhân 1 nhập viện vào khoa ICU (ID = 3)
CALL EmergencyAdmitPatient(1, 102, NOW(), 3, @response2);
SELECT @response2 AS 'Kết quả 2';

-- Kiểm chứng: Không có lịch khám nào mới tạo ra cho lượt gọi lỗi này

CALL EmergencyAdmitPatient(1, 101, NOW(), 2, @response3);
SELECT @response3 AS 'Kết quả 3';

CALL EmergencyAdmitPatient(3, 103, NOW(), 99, @response4);
SELECT @response4 AS 'Kết quả 4';