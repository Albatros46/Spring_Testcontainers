package io.github.albatros46.loans.service;

import io.github.albatros46.loans.domain.Book;
import io.github.albatros46.loans.domain.Loan;
import io.github.albatros46.loans.error.BookAlreadyLentException;
import io.github.albatros46.loans.error.BookNotFoundException;
import io.github.albatros46.loans.error.LoanAlreadyReturnedException;
import io.github.albatros46.loans.error.LoanNotFoundException;
import io.github.albatros46.loans.repository.BookRepository;
import io.github.albatros46.loans.repository.LoanRepository;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.Optional;

@Service
public class LoanService {

    private final BookRepository books;
    private final LoanRepository loans;

    public LoanService(BookRepository books, LoanRepository loans) {
        this.books = books;
        this.loans = loans;
    }

    @Transactional
    public Loan lend(Long bookId, String memberEmail) {
        Book book = books.findById(bookId).orElseThrow(() -> new BookNotFoundException(bookId));
        if (loans.existsByBook_IdAndReturnedAtIsNull(bookId)) throw new BookAlreadyLentException(bookId);
        try {
            return loans.saveAndFlush(new Loan(book, memberEmail));
        } catch (DataIntegrityViolationException e) {
            throw new BookAlreadyLentException(bookId);
        }
    }

    @Transactional
    public Loan giveBack(Long loanId) {
        Loan loan = loans.findById(loanId).orElseThrow(() -> new LoanNotFoundException(loanId));
        if (loan.getReturnedAt() != null) throw new LoanAlreadyReturnedException(loanId);
        loan.giveBack();
        return loans.saveAndFlush(loan);
    }
}
