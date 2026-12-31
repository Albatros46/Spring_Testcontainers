CREATE TABLE loan (
    id BIGSERIAL PRIMARY KEY,
    book_id BIGINT NOT NULL REFERENCES book (id),
    member_email VARCHAR(255) NOT NULL,
    lent_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now(),
    returned_at TIMESTAMP WITH TIME ZONE
);

CREATE UNIQUE INDEX uk_loan_one_open_per_book ON loan (book_id) WHERE returned_at IS NULL;
