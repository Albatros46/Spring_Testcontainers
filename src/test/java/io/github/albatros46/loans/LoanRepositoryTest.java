package io.github.albatros46.loans;

import io.github.albatros46.loans.domain.Book;
import io.github.albatros46.loans.domain.Loan;
import io.github.albatros46.loans.repository.BookRepository;
import io.github.albatros46.loans.repository.LoanRepository;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.data.jpa.test.autoconfigure.DataJpaTest;
import org.springframework.boot.jdbc.test.autoconfigure.AutoConfigureTestDatabase;
import org.springframework.context.annotation.Import;
import org.springframework.dao.DataIntegrityViolationException;
import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

@DataJpaTest
@AutoConfigureTestDatabase(replace = AutoConfigureTestDatabase.Replace.NONE)
@Import(PostgresTestConfiguration.class)
class LoanRepositoryTest {

    @Autowired
    BookRepository books;

    @Autowired
    LoanRepository loans;

    @BeforeEach
    void cleanUp() {
        loans.deleteAllInBatch();
        books.deleteAllInBatch();
    }

    @Test
    void secondOpenLoanOfSameBookIsRejected() {
        Book book = books.saveAndFlush(new Book("978-0132350884", "Clean Code", "Robert C. Martin"));
        loans.saveAndFlush(new Loan(book, "reader1@example.com"));
        assertThatThrownBy(() -> loans.saveAndFlush(new Loan(book, "reader2@example.com")))
                .isInstanceOf(DataIntegrityViolationException.class);
    }

    @Test
    void returnedLoanAllowsNewLoan() {
        Book book = books.saveAndFlush(new Book("978-0135957059", "The Pragmatic Programmer", "Andrew Hunt"));
        Loan first = loans.saveAndFlush(new Loan(book, "reader1@example.com"));
        first.giveBack();
        loans.saveAndFlush(first);
        loans.saveAndFlush(new Loan(book, "reader2@example.com"));
        assertThat(loans.count()).isEqualTo(2);
        assertThat(loans.existsByBook_IdAndReturnedAtIsNull(book.getId())).isTrue();
    }

    @Test
    void openLoanIsDetected() {
        Book book = books.saveAndFlush(new Book("978-0201633610", "Design Patterns", "Erich Gamma"));
        assertThat(loans.existsByBook_IdAndReturnedAtIsNull(book.getId())).isFalse();
        loans.saveAndFlush(new Loan(book, "reader1@example.com"));
        assertThat(loans.existsByBook_IdAndReturnedAtIsNull(book.getId())).isTrue();
    }
}
