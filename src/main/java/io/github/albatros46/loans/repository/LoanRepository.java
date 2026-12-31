package io.github.albatros46.loans.repository;

import io.github.albatros46.loans.domain.Loan;
import org.springframework.data.jpa.repository.JpaRepository;

import java.util.Optional;

public interface LoanRepository extends JpaRepository<Loan, Long> {
    boolean existsByBook_IdAndReturnedAtIsNull(Long bookId);
}
