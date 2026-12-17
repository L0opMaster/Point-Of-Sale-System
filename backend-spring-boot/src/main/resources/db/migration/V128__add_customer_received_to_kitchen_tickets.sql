-- The waiter-side "food delivered to the customer" confirmation, layered on
-- top of the kitchen's own WAITING/COOKING/FINISHED flow. The kitchen never
-- sets or sees this — see KitchenTicketService#markCustomerReceived.
ALTER TABLE kitchen_tickets ADD COLUMN customer_received_at TIMESTAMP NULL;
