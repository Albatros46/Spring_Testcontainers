package io.github.albatros46.loans;

import io.github.albatros46.loans.domain.Book;
import io.github.albatros46.loans.repository.BookRepository;
import io.github.albatros46.loans.repository.LoanRepository;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.data.jpa.test.autoconfigure.DataJpaTest;
import org.springframework.boot.jdbc.test.autoconfigure.AutoConfigureTestDatabase;
import org.springframework.context.annotation.Import;
import java.util.List;
import static org.assertj.core.api.Assertions.assertThat;

@DataJpaTest
@AutoConfigureTestDatabase(replace = AutoConfigureTestDatabase.Replace.NONE)
@Import(PostgresTestConfiguration.class)
public class BookRepositoryTest {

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
    void savedBookCanBeFound() {
        Book saved = books.saveAndFlush(new Book("978-0132350884", "Clean Code", "Robert C. Martin"));
        assertThat(books.findById(saved.getId())).get().extracting(Book::getIsbn, Book::getTitle).containsExactly("978-0132350884", "Clean Code");
    }

    @Test
    void searchMatchesTitleCaseInsensitively() {
        books.saveAndFlush(new Book("978-0132350884", "Clean Code", "Robert C. Martin"));
        books.saveAndFlush(new Book("978-0135957059", "The Pragmatic Programmer", "Andrew Hunt"));
        List<Book> found = books.search("clean");
        assertThat(found).extracting(Book::getTitle).containsExactly("Clean Code");
    }

    @Test
    void searchMatchesAuthor() {
        books.saveAndFlush(new Book("978-0132350884", "Clean Code", "Robert C. Martin"));
        books.saveAndFlush(new Book("978-0135957059", "The Pragmatic Programmer", "Andrew Hunt"));
        List<Book> found = books.search("HUNT");
        assertThat(found).extracting(Book::getTitle).containsExactly("The Pragmatic Programmer");
    }
}
