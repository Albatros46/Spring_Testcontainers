package io.github.albatros46.loans.service;

import io.github.albatros46.loans.domain.Book;
import io.github.albatros46.loans.error.BookNotFoundException;
import io.github.albatros46.loans.error.DuplicateIsbnException;
import io.github.albatros46.loans.repository.BookRepository;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.List;

@Service
public class BookService {

    private final BookRepository books;

    public BookService(BookRepository books) {
        this.books = books;
    }

    @Transactional
    public Book create(String isbn, String title, String author) {
        if (books.existsByIsbn(isbn)) {
            throw new DuplicateIsbnException(isbn);
        }
        try {
            return books.saveAndFlush(new Book(isbn, title, author));
        } catch (DataIntegrityViolationException e) {
            throw new DuplicateIsbnException(isbn);
        }
    }

    @Transactional(readOnly = true)
    public Book get(Long id) {
        return books.findById(id).orElseThrow(() -> new BookNotFoundException(id));
    }

    @Transactional(readOnly = true)
    public List<Book> search(String query) {
        return books.search(query == null ? "" : query.trim());
    }
}
