-- V175: who approved a void. sales already has voided_at, voided_by_id and void_reason (V1) - the application now fills them for
-- every void and every deleted held ticket; this adds the approver (the manager whose one-time approval token let the void through,
-- NULL when the voider held VOID_SALE themselves or the ticket needed no approval).
ALTER TABLE sales
  ADD COLUMN void_approver_id BIGINT NULL,
  ADD CONSTRAINT fk_sales_void_approver FOREIGN KEY (void_approver_id) REFERENCES users (id);
CREATE INDEX idx_sales_voided_at ON sales (voided_at);
