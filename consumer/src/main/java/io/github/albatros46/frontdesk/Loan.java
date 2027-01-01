package io.github.albatros46.frontdesk;

import java.time.Instant;

public record Loan(Long id, Long bookId, String memberEmail, Instant lentAt, Instant returnedAt) {}

